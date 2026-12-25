import os
import logging
from collections import defaultdict

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import select, func
from sqlalchemy.orm import Session, selectinload

from app.api.dependencies import get_current_user
from app.db.session import get_db
from app.core.config import settings
from app.core.rate_limit import limiter
from app.models.user import User
from app.models.marketplace import PartnerRestaurant, RestaurantMember, RestaurantMenuItem, RestaurantOrder, RestaurantOrderItem, RestaurantOrderStatusHistory, RestaurantCommissionEvent, utcnow
from app.schemas.marketplace import OrderCreateIn, RecommendationIn, StatusUpdateIn, MenuAvailabilityIn, MenuPriceIn, RefundIn
from app.schemas.recipe_generator import RecipeGenerationRequest
from app.services.ai_recipe_generator import AIConfigurationError, AIProviderUnavailableError, AIQuotaExceededError, AIResponseParseError, AITimeoutError, build_anonymized_prompt, get_ai_provider, validate_and_enrich_recipe

router = APIRouter()
logger = logging.getLogger("nutriscan.marketplace")
TRANSITIONS = {
    "PLACED": {"ACCEPTED", "REJECTED", "CANCELLED"},
    "ACCEPTED": {"PREPARING"},
    "PREPARING": {"READY_FOR_PICKUP", "OUT_FOR_DELIVERY"},
    "READY_FOR_PICKUP": {"DELIVERED"},
    "OUT_FOR_DELIVERY": {"DELIVERED"},
    "REJECTED": set(), "CANCELLED": set(), "DELIVERED": set(),
}


def demo_mode() -> bool:
    return os.getenv("SMARTMEAL_DEMO_MODE", "false").lower() in {"1", "true", "yes"}


def _scope():
    return PartnerRestaurant.is_demo.is_(demo_mode())


def _order_scope():
    return RestaurantOrder.restaurant_id.in_(select(PartnerRestaurant.id).where(_scope()))


def _restaurant(db: Session, restaurant_id: int) -> PartnerRestaurant:
    restaurant = db.scalar(select(PartnerRestaurant).where(PartnerRestaurant.id == restaurant_id, PartnerRestaurant.is_active.is_(True), _scope()))
    if restaurant is None:
        raise HTTPException(404, "Restaurant not found.")
    return restaurant


def _owner_restaurant(db: Session, user: User) -> PartnerRestaurant:
    restaurant = db.scalar(select(PartnerRestaurant).join(RestaurantMember).where(RestaurantMember.user_id == user.id, RestaurantMember.is_active.is_(True), RestaurantMember.role.in_(["owner", "manager"]), PartnerRestaurant.is_active.is_(True), _scope()))
    if restaurant is None:
        raise HTTPException(403, "No active restaurant is assigned to this account.")
    return restaurant


def _menu_json(item: RestaurantMenuItem) -> dict:
    return {"id": item.id, "name": item.name, "description": item.description, "price_paise": item.price_paise, "ingredients": item.ingredients, "allergens": item.allergens, "nutrition": item.nutrition, "nutrition_status": item.nutrition_status, "diet": item.diet, "meal_types": item.meal_types, "prep_minutes": item.prep_minutes, "is_available": item.is_available and item.is_active}


def _order_json(order: RestaurantOrder, *, owner: bool = False) -> dict:
    restaurant = order.restaurant
    result = {"id": order.id, "status": order.status, "fulfillment": order.fulfillment, "restaurant_id": order.restaurant_id, "restaurant_name": restaurant.name if restaurant else "", "subtotal_paise": order.subtotal_paise, "delivery_paise": order.delivery_paise, "total_paise": order.total_paise, "payment_method": order.payment_method, "payment_status": order.payment_status, "created_at": order.created_at.isoformat(), "items": [{"name": i.name_snapshot, "quantity": i.quantity, "unit_price_paise": i.unit_price_paise, "nutrition": i.nutrition_snapshot, "nutrition_status": i.nutrition_status_snapshot} for i in order.items]}
    if owner:
        result.update({"customer_name": order.customer_name, "customer_phone": order.customer_phone, "address": order.address, "instructions": order.instructions})
    return result


@router.get("/restaurants")
def list_restaurants(include_menu: bool = True, db: Session = Depends(get_db)):
    rows = db.scalars(select(PartnerRestaurant).options(selectinload(PartnerRestaurant.menu_items)).where(PartnerRestaurant.is_active.is_(True), _scope()).order_by(PartnerRestaurant.id)).all()
    return [{"id": r.id, "name": r.name, "slug": r.slug, "description": r.description, "cuisine": r.cuisine, "location_label": r.location_label, "logo_url": r.logo_url, "is_demo": r.is_demo, "is_open": r.is_open, "delivery_enabled": r.delivery_enabled, "pickup_enabled": r.pickup_enabled, "prep_minutes": r.prep_minutes, "minimum_order_paise": r.minimum_order_paise, "schedule": r.schedule, "menu_items": [_menu_json(m) for m in r.menu_items if m.is_active] if include_menu else []} for r in rows]


@router.get("/restaurants/{restaurant_id}")
def get_restaurant(restaurant_id: int, db: Session = Depends(get_db)):
    r = _restaurant(db, restaurant_id)
    return {"id": r.id, "name": r.name, "cuisine": r.cuisine, "description": r.description, "location_label": r.location_label, "is_demo": r.is_demo, "is_open": r.is_open, "delivery_enabled": r.delivery_enabled, "pickup_enabled": r.pickup_enabled, "menu_items": [_menu_json(m) for m in r.menu_items if m.is_active]}


@router.get("/restaurants/{restaurant_id}/menu")
def restaurant_menu(restaurant_id: int, db: Session = Depends(get_db)):
    r = _restaurant(db, restaurant_id)
    return [_menu_json(m) for m in r.menu_items if m.is_active]


@router.get("/menu/search")
def search_menu(ingredients: list[str] = Query(default=[]), cuisine: str | None = None, diet: str | None = None, max_price: int | None = Query(default=None, ge=0), meal_type: str | None = None, db: Session = Depends(get_db)):
    stmt = select(RestaurantMenuItem).join(PartnerRestaurant).options(selectinload(RestaurantMenuItem.restaurant)).where(PartnerRestaurant.is_active.is_(True), PartnerRestaurant.is_open.is_(True), PartnerRestaurant.is_demo.is_(demo_mode()), RestaurantMenuItem.is_active.is_(True), RestaurantMenuItem.is_available.is_(True))
    if cuisine and cuisine.lower() not in {"any", "any cuisine"}: stmt = stmt.where(PartnerRestaurant.cuisine.ilike(f"%{cuisine[:80]}%"))
    if diet and diet.lower() not in {"any", "any diet"}: stmt = stmt.where(RestaurantMenuItem.diet == diet.lower().replace(" ", "_"))
    if max_price is not None: stmt = stmt.where(RestaurantMenuItem.price_paise <= max_price * 100)
    if meal_type: stmt = stmt.where(RestaurantMenuItem.meal_types.contains([meal_type.lower()]))
    terms = {x.strip().lower() for x in ingredients if x.strip()}
    found = db.scalars(stmt).all()
    if terms: found = [m for m in found if terms.intersection({x.lower() for x in m.ingredients})]
    return [{**_menu_json(m), "restaurant_id": m.restaurant_id, "restaurant_name": m.restaurant.name, "cuisine": m.restaurant.cuisine, "is_demo": m.restaurant.is_demo} for m in found]


@router.post("/meal-recommendations")
async def meal_recommendations(payload: RecommendationIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    if settings.rate_limit_enabled:
        allowed, retry_after = limiter.check_rate_limit(f"marketplace_recommend:user:{user.id}", settings.rate_limit_recipe_requests, settings.rate_limit_recipe_window_seconds)
        if not allowed: raise HTTPException(429, "Meal recommendation limit reached. Please retry shortly.", headers={"Retry-After": str(retry_after)})
    terms = {x.strip().lower() for x in payload.ingredients if x.strip()}
    rows = db.scalars(select(RestaurantMenuItem).join(PartnerRestaurant).options(selectinload(RestaurantMenuItem.restaurant)).where(PartnerRestaurant.is_active.is_(True), PartnerRestaurant.is_open.is_(True), PartnerRestaurant.is_demo.is_(demo_mode()), RestaurantMenuItem.is_active.is_(True), RestaurantMenuItem.is_available.is_(True), RestaurantMenuItem.price_paise <= payload.max_price * 100)).all()
    meals = []
    profile = user.profile if user.profile and user.profile.onboarding_completed else None
    allergies = {str(x).strip().lower() for x in (profile.allergies or [])} if profile else set()
    selected_diet = payload.diet.lower().replace(" ", "_")
    if selected_diet in {"any_diet", "any"} and profile and profile.dietary_preference in {"vegetarian", "vegan", "eggitarian"}:
        selected_diet = profile.dietary_preference
    for item in rows:
        matched = terms.intersection({x.lower() for x in item.ingredients})
        if not matched: continue
        declared = {x.lower() for x in item.ingredients} | {x.lower() for x in item.allergens}
        if any(a in declared for a in allergies): continue
        if payload.meal_type.lower() not in item.meal_types: continue
        if selected_diet not in {"any_diet", "any", "omnivore"} and item.diet != selected_diet: continue
        if payload.cuisine.lower() not in {"any cuisine", "any"} and payload.cuisine.lower() not in item.restaurant.cuisine.lower(): continue
        protein = float(item.nutrition.get("protein", 0))
        pref = payload.nutrition_preference.lower().replace(" ", "_")
        if pref == "high_protein" and protein < 20: continue
        if pref == "low_calorie" and float(item.nutrition.get("calories", 0)) > 400: continue
        if pref == "high_fibre" and float(item.nutrition.get("fiber", 0)) < 6: continue
        reason = f"Matches {len(matched)} supplied ingredient(s); {protein:g} g protein per serving. Nutrition is {item.nutrition_status}." if matched else f"Fits your {payload.meal_type} and nutrition filters; no supplied ingredients are listed for this dish."
        meals.append({"id": item.id, "name": item.name, "description": item.description, "reason": reason, "menu_item_id": item.id, "restaurant_id": item.restaurant_id, "restaurant_name": item.restaurant.name, "price_paise": item.price_paise, "nutrition": item.nutrition, "nutrition_status": item.nutrition_status, "ingredients": item.ingredients})
    meals.sort(key=lambda x: (not bool(terms.intersection({i.lower() for i in x["ingredients"]})), -float(x["nutrition"].get("protein", 0))))
    home_recipe = None
    recipe_request = RecipeGenerationRequest(available_ingredients=payload.ingredients, target_servings=1, meal_type=payload.meal_type, cuisine_preference=payload.cuisine, budget_tier="budget" if payload.max_price <= 150 else "moderate")
    prompt, system_instruction = build_anonymized_prompt(recipe_request, profile)
    try:
        raw_recipe, metadata = await get_ai_provider().generate_structured_recipe(prompt, system_instruction)
        safe_recipe = validate_and_enrich_recipe(raw_recipe, profile, db, metadata)
        home_recipe = safe_recipe.model_dump(mode="json")
    except (AIConfigurationError, AIProviderUnavailableError, AIQuotaExceededError, AIResponseParseError, AITimeoutError) as exc:
        logger.info("SmartMeal recipe suggestion fallback type=%s", type(exc).__name__)
    except Exception as exc:
        logger.warning("SmartMeal recipe suggestion fallback type=%s", type(exc).__name__)
    return {"recommendations": meals[:20], "source": "active_database_menu", "ai_available": home_recipe is not None, "home_recipe": home_recipe, "message": "Restaurant matches are always sourced from active database menu items. AI recipe suggestions are validated by NutriScan nutrition and allergy checks."}


@router.post("/orders", status_code=status.HTTP_201_CREATED)
def create_order(payload: OrderCreateIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    if not demo_mode():
        raise HTTPException(503, "Live marketplace checkout is disabled until a real payment and fulfilment provider is configured.")
    existing = db.scalar(select(RestaurantOrder).options(selectinload(RestaurantOrder.items), selectinload(RestaurantOrder.restaurant)).where(RestaurantOrder.customer_id == user.id, RestaurantOrder.idempotency_key == payload.idempotency_key))
    if existing: return _order_json(existing)
    restaurant = _restaurant(db, payload.restaurant_id)
    if not restaurant.is_open: raise HTTPException(409, "Restaurant is closed.")
    if payload.fulfillment == "delivery" and not restaurant.delivery_enabled: raise HTTPException(409, "Delivery is not available for this restaurant.")
    if payload.fulfillment == "pickup" and not restaurant.pickup_enabled: raise HTTPException(409, "Pickup is not available for this restaurant.")
    ids = [line.menu_item_id for line in payload.items]
    if len(ids) != len(set(ids)): raise HTTPException(422, "Each menu item must appear once; use quantity.")
    menu = db.scalars(select(RestaurantMenuItem).where(RestaurantMenuItem.restaurant_id == restaurant.id, RestaurantMenuItem.id.in_(ids), RestaurantMenuItem.is_active.is_(True), RestaurantMenuItem.is_available.is_(True))).all()
    by_id = {m.id: m for m in menu}
    if len(by_id) != len(ids): raise HTTPException(409, "A menu item is unavailable or does not belong to this restaurant.")
    subtotal = sum(by_id[line.menu_item_id].price_paise * line.quantity for line in payload.items)
    if subtotal < restaurant.minimum_order_paise: raise HTTPException(409, "Order is below the restaurant minimum.")
    if payload.fulfillment == "delivery" and not (payload.address or "").strip(): raise HTTPException(422, "A delivery address is required.")
    order = RestaurantOrder(customer_id=user.id, restaurant_id=restaurant.id, idempotency_key=payload.idempotency_key, fulfillment=payload.fulfillment, customer_name=payload.customer_name.strip() if payload.customer_name else user.full_name, customer_phone=payload.customer_phone.strip(), address=payload.address.strip() if payload.address else None, instructions=payload.instructions.strip(), subtotal_paise=subtotal, delivery_paise=0, total_paise=subtotal, payment_method="demo", payment_status="DEMO_AUTHORIZED")
    order.items = [RestaurantOrderItem(menu_item_id=m.id, name_snapshot=m.name, unit_price_paise=m.price_paise, quantity=line.quantity, nutrition_snapshot=dict(m.nutrition), nutrition_status_snapshot=m.nutrition_status, ingredients_snapshot=list(m.ingredients), allergens_snapshot=list(m.allergens)) for line in payload.items for m in [by_id[line.menu_item_id]]]
    order.history.append(RestaurantOrderStatusHistory(actor_user_id=user.id, from_status=None, to_status="PLACED"))
    try:
        db.add(order); db.commit()
    except Exception:
        db.rollback()
        duplicate = db.scalar(select(RestaurantOrder).options(selectinload(RestaurantOrder.items), selectinload(RestaurantOrder.restaurant)).where(RestaurantOrder.customer_id == user.id, RestaurantOrder.idempotency_key == payload.idempotency_key))
        if duplicate: return _order_json(duplicate)
        raise
    db.refresh(order)
    return _order_json(order)


@router.get("/orders")
def customer_orders(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    rows = db.scalars(select(RestaurantOrder).options(selectinload(RestaurantOrder.items), selectinload(RestaurantOrder.restaurant)).where(RestaurantOrder.customer_id == user.id, _order_scope()).order_by(RestaurantOrder.created_at.desc()).limit(100)).all()
    return {"items": [_order_json(o) for o in rows]}


@router.get("/orders/{order_id}")
def customer_order(order_id: int, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    order = db.scalar(select(RestaurantOrder).options(selectinload(RestaurantOrder.items), selectinload(RestaurantOrder.restaurant), selectinload(RestaurantOrder.history)).where(RestaurantOrder.id == order_id, RestaurantOrder.customer_id == user.id, _order_scope()))
    if order is None: raise HTTPException(404, "Order not found.")
    result = _order_json(order); result["timeline"] = [{"status": h.to_status, "created_at": h.created_at.isoformat(), "reason": h.reason} for h in order.history]
    return result


@router.post("/orders/{order_id}/cancel")
def cancel_order(order_id: int, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    order = db.scalar(select(RestaurantOrder).where(RestaurantOrder.id == order_id, RestaurantOrder.customer_id == user.id, _order_scope()))
    if order is None: raise HTTPException(404, "Order not found.")
    if "CANCELLED" not in TRANSITIONS.get(order.status, set()): raise HTTPException(409, "This order can no longer be cancelled.")
    order.status = "CANCELLED"; order.updated_at = utcnow(); order.payment_status = "DEMO_VOIDED"; order.commission_status = "not_earned"
    order.history.append(RestaurantOrderStatusHistory(actor_user_id=user.id, from_status="PLACED", to_status="CANCELLED")); db.commit()
    return {"id": order.id, "status": order.status, "payment_status": order.payment_status}


@router.get("/restaurant/orders")
def owner_orders(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    restaurant = _owner_restaurant(db, user)
    rows = db.scalars(select(RestaurantOrder).options(selectinload(RestaurantOrder.items), selectinload(RestaurantOrder.restaurant)).where(RestaurantOrder.restaurant_id == restaurant.id).order_by(RestaurantOrder.created_at.desc()).limit(200)).all()
    return {"restaurant": {"id": restaurant.id, "name": restaurant.name}, "items": [_order_json(o, owner=True) for o in rows]}


@router.patch("/restaurant/orders/{order_id}/status")
def update_order_status(order_id: int, payload: StatusUpdateIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    restaurant = _owner_restaurant(db, user)
    order = db.scalar(select(RestaurantOrder).where(RestaurantOrder.id == order_id, RestaurantOrder.restaurant_id == restaurant.id).with_for_update())
    if order is None: raise HTTPException(404, "Order not found.")
    if payload.status not in TRANSITIONS.get(order.status, set()): raise HTTPException(409, f"Invalid transition from {order.status} to {payload.status}.")
    if payload.status == "REJECTED" and not payload.reason: raise HTTPException(422, "A rejection reason is required.")
    if payload.status == "READY_FOR_PICKUP" and order.fulfillment != "pickup": raise HTTPException(409, "This order is not a pickup order.")
    if payload.status == "OUT_FOR_DELIVERY" and order.fulfillment != "delivery": raise HTTPException(409, "This order is not a delivery order.")
    before = order.status; order.status = payload.status; order.rejection_reason = payload.reason if payload.status == "REJECTED" else None; order.updated_at = utcnow()
    if payload.status == "DELIVERED":
        order.commission_paise = (order.subtotal_paise * order.commission_rate_bps + 5000) // 10000
        order.commission_status = "earned"
        order.payment_status = "DEMO_COMPLETED"
        order.commission_events = [RestaurantCommissionEvent(event_key="completion", event_type="earned", amount_paise=order.commission_paise, rate_bps=order.commission_rate_bps)]
    elif payload.status in {"REJECTED", "CANCELLED"}:
        order.commission_paise = 0; order.commission_status = "not_earned"
        if order.payment_method == "demo": order.payment_status = "DEMO_VOIDED"
    order.history.append(RestaurantOrderStatusHistory(actor_user_id=user.id, from_status=before, to_status=payload.status, reason=payload.reason)); db.commit()
    return {"id": order.id, "status": order.status, "commission_paise": order.commission_paise, "commission_status": order.commission_status, "message": "Demo status update; no funds were transferred."}


@router.post("/restaurant/orders/{order_id}/refund")
def refund_order(order_id: int, payload: RefundIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    restaurant = _owner_restaurant(db, user)
    order = db.scalar(select(RestaurantOrder).where(RestaurantOrder.id == order_id, RestaurantOrder.restaurant_id == restaurant.id).with_for_update())
    if order is None: raise HTTPException(404, "Order not found.")
    if order.status != "DELIVERED" or order.payment_status == "DEMO_REFUNDED": raise HTTPException(409, "Only a completed, unrefunded order can be refunded.")
    order.payment_status = "DEMO_REFUNDED"; order.commission_status = "reversed"; order.updated_at = utcnow()
    order.commission_events.append(RestaurantCommissionEvent(event_key="refund", event_type="reversal", amount_paise=-order.commission_paise, rate_bps=order.commission_rate_bps))
    order.history.append(RestaurantOrderStatusHistory(actor_user_id=user.id, from_status="DELIVERED", to_status="DELIVERED", reason=f"Demo refund: {payload.reason}"))
    db.commit()
    return {"id": order.id, "payment_status": order.payment_status, "commission_status": order.commission_status, "refunded_paise": order.total_paise, "message": "Simulated refund only; no payment gateway transaction occurred."}


@router.get("/restaurant/dashboard")
def owner_dashboard(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    restaurant = _owner_restaurant(db, user)
    total = db.scalar(select(func.coalesce(func.sum(RestaurantOrder.subtotal_paise), 0)).where(RestaurantOrder.restaurant_id == restaurant.id, RestaurantOrder.status == "DELIVERED", RestaurantOrder.payment_status != "DEMO_REFUNDED")) or 0
    commission = db.scalar(select(func.coalesce(func.sum(RestaurantCommissionEvent.amount_paise), 0)).join(RestaurantOrder, RestaurantCommissionEvent.order_id == RestaurantOrder.id).where(RestaurantOrder.restaurant_id == restaurant.id, RestaurantOrder.status == "DELIVERED")) or 0
    counts = db.execute(select(RestaurantOrder.status, func.count()).where(RestaurantOrder.restaurant_id == restaurant.id).group_by(RestaurantOrder.status)).all()
    return {"restaurant": {"id": restaurant.id, "name": restaurant.name, "is_open": restaurant.is_open}, "completed_food_subtotal_paise": total, "platform_commission_paise": commission, "restaurant_proceeds_paise": total - commission, "status_counts": {s: c for s, c in counts}}


@router.patch("/restaurant/menu/{item_id}/availability")
def set_availability(item_id: int, payload: MenuAvailabilityIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    restaurant = _owner_restaurant(db, user); item = db.scalar(select(RestaurantMenuItem).where(RestaurantMenuItem.id == item_id, RestaurantMenuItem.restaurant_id == restaurant.id))
    if item is None: raise HTTPException(404, "Menu item not found.")
    item.is_available = payload.is_available; db.commit(); return _menu_json(item)


@router.patch("/restaurant/menu/{item_id}/price")
def set_price(item_id: int, payload: MenuPriceIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    restaurant = _owner_restaurant(db, user); item = db.scalar(select(RestaurantMenuItem).where(RestaurantMenuItem.id == item_id, RestaurantMenuItem.restaurant_id == restaurant.id))
    if item is None: raise HTTPException(404, "Menu item not found.")
    item.price_paise = payload.price_paise; db.commit(); return _menu_json(item)


@router.get("/restaurant/menu")
def owner_menu(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    restaurant = _owner_restaurant(db, user)
    return {"restaurant": {"id": restaurant.id, "name": restaurant.name}, "items": [_menu_json(m) for m in restaurant.menu_items]}


@router.patch("/restaurant/open-status")
def set_open_status(is_open: bool = Query(...), user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    restaurant = _owner_restaurant(db, user); restaurant.is_open = is_open; db.commit()
    return {"restaurant_id": restaurant.id, "is_open": restaurant.is_open}
