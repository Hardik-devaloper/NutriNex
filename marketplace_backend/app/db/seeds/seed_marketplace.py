"""Idempotent demo-only SmartMeal seed. Never touches non-demo rows."""
import os

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import settings
from app.db.session import SessionLocal
from app.models.marketplace import PartnerRestaurant, RestaurantMember, RestaurantMenuItem
from app.models.user import User

RESTAURANTS = [
    ("protein-kitchen", "Protein Kitchen", "High Protein / Fitness Meals", "Fictional NutriScan demo partner · Bengaluru demo zone", "SMARTMEAL_OWNER_PROTEIN_EMAIL", [
        ("Grilled Chicken Protein Bowl", 219, ["chicken", "rice", "broccoli", "tomato"], "non_vegetarian", 42, 48, 12, 520),
        ("Chicken Rice Bowl", 189, ["chicken", "rice", "onion", "pepper"], "non_vegetarian", 36, 52, 10, 470),
        ("Egg Protein Meal", 149, ["egg", "rice", "spinach", "tomato"], "eggitarian", 23, 42, 14, 390),
        ("Paneer Protein Bowl", 199, ["paneer", "rice", "capsicum", "onion"], "vegetarian", 28, 54, 18, 510),
        ("High Protein Chicken Wrap", 179, ["chicken", "whole wheat wrap", "lettuce", "yogurt"], "non_vegetarian", 34, 38, 11, 410),
        ("Boiled Egg Meal", 129, ["egg", "potato", "cucumber", "tomato"], "eggitarian", 19, 32, 12, 330)]),
    ("south-indian-healthy-hub", "South Indian Healthy Hub", "South Indian Healthy Food", "Fictional NutriScan demo partner · Bengaluru demo zone", "SMARTMEAL_OWNER_SOUTH_EMAIL", [
        ("Pesarattu", 119, ["moong dal", "ginger", "green chilli", "onion"], "vegan", 16, 34, 6, 270),
        ("Idli with Sambar", 109, ["rice", "urad dal", "lentils", "vegetables"], "vegan", 12, 48, 5, 290),
        ("Ragi Dosa", 129, ["ragi", "rice", "urad dal"], "vegan", 9, 38, 4, 230),
        ("Egg Dosa", 149, ["egg", "rice", "urad dal", "onion"], "eggitarian", 17, 39, 10, 320),
        ("Vegetable Upma", 99, ["semolina", "carrot", "peas", "onion"], "vegetarian", 8, 42, 9, 290),
        ("South Indian Veg Meal", 179, ["rice", "lentils", "vegetables", "curd"], "vegetarian", 14, 68, 12, 470)]),
    ("green-bowl-cafe", "Green Bowl Cafe", "Vegetarian / Healthy Meals", "Fictional NutriScan demo partner · Bengaluru demo zone", "SMARTMEAL_OWNER_GREEN_EMAIL", [
        ("Paneer Power Bowl", 209, ["paneer", "quinoa", "spinach", "tomato"], "vegetarian", 28, 42, 19, 460),
        ("Millet Vegetable Bowl", 169, ["millet", "broccoli", "carrot", "peas"], "vegan", 12, 54, 9, 360),
        ("Chickpea Protein Salad", 159, ["chickpea", "cucumber", "tomato", "lettuce"], "vegan", 19, 38, 8, 340),
        ("Mixed Vegetable Meal", 149, ["brown rice", "vegetables", "lentils"], "vegan", 13, 58, 8, 390),
        ("Healthy Curd Rice", 119, ["rice", "curd", "cucumber", "ginger"], "vegetarian", 10, 48, 9, 310),
        ("Sprouts Salad", 129, ["sprouts", "cucumber", "tomato", "lemon"], "vegan", 14, 26, 4, 210)])]


def seed(db: Session) -> int:
    if settings.is_production or os.getenv("SMARTMEAL_DEMO_MODE", "false").lower() not in {"1", "true", "yes"}:
        raise RuntimeError("Marketplace seed requires non-production environment and SMARTMEAL_DEMO_MODE=true.")
    created = 0
    for slug, name, cuisine, location, owner_env, dishes in RESTAURANTS:
        restaurant = db.scalar(select(PartnerRestaurant).where(PartnerRestaurant.slug == slug))
        if restaurant is None:
            restaurant = PartnerRestaurant(slug=slug, name=name, cuisine=cuisine, description="DEMO MARKETPLACE — fictional demonstration business; not a real restaurant or verified partnership.", location_label=location, is_demo=True, is_active=True, is_open=True, delivery_enabled=False, pickup_enabled=True, prep_minutes=25, minimum_order_paise=0, schedule={"daily": "09:00-21:00 demo hours"})
            db.add(restaurant); db.flush(); created += 1
        elif not restaurant.is_demo:
            raise RuntimeError(f"Refusing to reuse non-demo restaurant slug: {slug}")
        for name_, price, ingredients, diet, protein, carbs, fat, kcal in dishes:
            exists = db.scalar(select(RestaurantMenuItem.id).where(RestaurantMenuItem.restaurant_id == restaurant.id, RestaurantMenuItem.name == name_))
            if exists is None:
                db.add(RestaurantMenuItem(restaurant_id=restaurant.id, name=name_, description="Demo menu item. Nutrition is an estimate for a single serving.", price_paise=price * 100, ingredients=ingredients, allergens=["milk"] if any(x in ingredients for x in ["paneer", "curd", "yogurt"]) else [], nutrition={"calories": kcal, "protein": protein, "carbs": carbs, "fat": fat, "fiber": 5}, nutrition_status="estimated", diet=diet, meal_types=["breakfast", "lunch", "dinner"], prep_minutes=20, is_available=True, is_active=True))
        owner_email = os.getenv(owner_env, "").strip().lower()
        if owner_email:
            owner = db.scalar(select(User).where(User.email == owner_email, User.is_active.is_(True)))
            if owner is None:
                raise RuntimeError(f"Configured demo owner must exist as an active account: {owner_env}")
            member = db.scalar(select(RestaurantMember).where(RestaurantMember.restaurant_id == restaurant.id, RestaurantMember.user_id == owner.id))
            if member is None:
                db.add(RestaurantMember(restaurant_id=restaurant.id, user_id=owner.id, role="owner", is_active=True))
    db.commit()
    return created


if __name__ == "__main__":
    with SessionLocal() as session:
        print(f"Created {seed(session)} demo restaurants (existing demo seed rows preserved).")
