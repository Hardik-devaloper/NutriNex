import os
import unittest
import asyncio
from types import SimpleNamespace
from unittest.mock import patch

from fastapi import HTTPException
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session

from app.db.base import Base
from app.models.user import User
from app.models.marketplace import PartnerRestaurant, RestaurantMember, RestaurantMenuItem, RestaurantOrder, RestaurantCommissionEvent
from app.schemas.marketplace import OrderCreateIn, OrderLineIn, StatusUpdateIn, RefundIn, RecommendationIn, MenuAvailabilityIn
from app.api.marketplace import create_order, update_order_status, customer_orders, customer_order, owner_orders, refund_order, set_availability, meal_recommendations
from app.core.config import settings
from app.db.seeds.seed_marketplace import seed


class SmartMealMarketplaceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.engine = create_engine("sqlite:///:memory:", connect_args={"check_same_thread": False})
        Base.metadata.create_all(cls.engine)

    def setUp(self):
        os.environ["SMARTMEAL_DEMO_MODE"] = "true"
        self.db = Session(self.engine)
        self.db.query(RestaurantCommissionEvent).delete()
        self.db.query(RestaurantOrder).delete()
        self.db.query(RestaurantMenuItem).delete()
        self.db.query(RestaurantMember).delete()
        self.db.query(PartnerRestaurant).delete()
        self.db.query(User).delete()
        self.customer = User(email="customer@example.test", password_hash="x", full_name="Demo Customer", is_active=True)
        self.owner = User(email="owner@example.test", password_hash="x", full_name="Demo Owner", is_active=True)
        self.other = User(email="other@example.test", password_hash="x", full_name="Other Owner", is_active=True)
        self.db.add_all([self.customer, self.owner, self.other]); self.db.flush()
        self.restaurant = PartnerRestaurant(slug="test-demo", name="Test Kitchen", cuisine="South Indian", description="demo", location_label="Demo", is_demo=True, is_active=True, is_open=True, delivery_enabled=False, pickup_enabled=True, prep_minutes=20, minimum_order_paise=0, schedule={})
        self.db.add(self.restaurant); self.db.flush()
        self.menu = RestaurantMenuItem(restaurant_id=self.restaurant.id, name="Protein bowl", description="demo", price_paise=20000, ingredients=["chicken", "rice"], allergens=[], nutrition={"calories": 500, "protein": 32, "carbs": 50, "fat": 10}, nutrition_status="estimated", diet="non_vegetarian", meal_types=["lunch"], prep_minutes=20, is_available=True, is_active=True)
        self.db.add_all([self.menu, RestaurantMember(restaurant_id=self.restaurant.id, user_id=self.owner.id, role="owner", is_active=True)]); self.db.commit()

    def tearDown(self):
        self.db.rollback(); self.db.close()

    def order(self, key="order-key-0001"):
        return create_order(OrderCreateIn(restaurant_id=self.restaurant.id, idempotency_key=key, fulfillment="pickup", payment_method="demo", items=[OrderLineIn(menu_item_id=self.menu.id, quantity=1)]), user=self.customer, db=self.db)

    def test_server_calculates_price_and_snapshots_nutrition(self):
        result = self.order()
        self.assertEqual(result["subtotal_paise"], 20000)
        order = self.db.scalar(select(RestaurantOrder).where(RestaurantOrder.id == result["id"]))
        self.assertEqual(order.items[0].nutrition_snapshot["protein"], 32)

    def test_idempotency_returns_one_order(self):
        one = self.order(); two = self.order()
        self.assertEqual(one["id"], two["id"])
        self.assertEqual(self.db.query(RestaurantOrder).count(), 1)

    def test_unavailable_item_is_rejected(self):
        self.menu.is_available = False; self.db.commit()
        with self.assertRaises(HTTPException) as error: self.order()
        self.assertEqual(error.exception.status_code, 409)

    def test_wrong_restaurant_item_is_rejected(self):
        other_restaurant = PartnerRestaurant(slug="other-demo", name="Other", cuisine="Other", description="", location_label="", is_demo=True, is_active=True, is_open=True, delivery_enabled=False, pickup_enabled=True, prep_minutes=20, minimum_order_paise=0, schedule={})
        self.db.add(other_restaurant); self.db.commit()
        with self.assertRaises(HTTPException): create_order(OrderCreateIn(restaurant_id=other_restaurant.id, idempotency_key="order-key-0002", items=[OrderLineIn(menu_item_id=self.menu.id, quantity=1)]), user=self.customer, db=self.db)

    def test_customer_order_isolation(self):
        result = self.order()
        self.assertEqual(customer_orders(user=self.customer, db=self.db)["items"][0]["id"], result["id"])
        self.assertEqual(customer_orders(user=self.other, db=self.db)["items"], [])
        with self.assertRaises(HTTPException) as error: customer_order(result["id"], user=self.other, db=self.db)
        self.assertEqual(error.exception.status_code, 404)

    def test_owner_isolation(self):
        result = self.order()
        self.assertEqual(owner_orders(user=self.owner, db=self.db)["items"][0]["id"], result["id"])
        with self.assertRaises(HTTPException) as error: owner_orders(user=self.other, db=self.db)
        self.assertEqual(error.exception.status_code, 403)

    def test_status_transition_and_commission_once(self):
        result = self.order(); order_id = result["id"]
        update_order_status(order_id, StatusUpdateIn(status="ACCEPTED"), user=self.owner, db=self.db)
        update_order_status(order_id, StatusUpdateIn(status="PREPARING"), user=self.owner, db=self.db)
        update_order_status(order_id, StatusUpdateIn(status="READY_FOR_PICKUP"), user=self.owner, db=self.db)
        completed = update_order_status(order_id, StatusUpdateIn(status="DELIVERED"), user=self.owner, db=self.db)
        self.assertEqual(completed["commission_paise"], 2000)
        self.assertEqual(len(self.db.scalars(select(RestaurantCommissionEvent).where(RestaurantCommissionEvent.order_id == order_id)).all()), 1)
        with self.assertRaises(HTTPException): update_order_status(order_id, StatusUpdateIn(status="DELIVERED"), user=self.owner, db=self.db)

    def test_cancel_before_acceptance(self):
        order_id = self.order()["id"]
        from app.api.marketplace import cancel_order
        cancelled = cancel_order(order_id, user=self.customer, db=self.db)
        self.assertEqual(cancelled["status"], "CANCELLED")

    def test_demo_refund_reverses_commission(self):
        order_id = self.order()["id"]
        for step in ("ACCEPTED", "PREPARING", "READY_FOR_PICKUP", "DELIVERED"):
            update_order_status(order_id, StatusUpdateIn(status=step), user=self.owner, db=self.db)
        refunded = refund_order(order_id, RefundIn(reason="Demo refund test"), user=self.owner, db=self.db)
        self.assertEqual(refunded["payment_status"], "DEMO_REFUNDED")
        events = self.db.scalars(select(RestaurantCommissionEvent).where(RestaurantCommissionEvent.order_id == order_id)).all()
        self.assertEqual(sum(e.amount_paise for e in events), 0)

    def test_owner_cannot_edit_another_restaurant_menu(self):
        restaurant_b = PartnerRestaurant(slug="owner-b-demo", name="Owner B", cuisine="Other", description="demo", location_label="Demo", is_demo=True, is_active=True, is_open=True, delivery_enabled=False, pickup_enabled=True, prep_minutes=20, minimum_order_paise=0, schedule={})
        self.db.add(restaurant_b); self.db.flush()
        self.db.add(RestaurantMember(restaurant_id=restaurant_b.id, user_id=self.other.id, role="owner", is_active=True)); self.db.commit()
        with self.assertRaises(HTTPException) as error:
            set_availability(self.menu.id, MenuAvailabilityIn(is_available=False), user=self.other, db=self.db)
        self.assertEqual(error.exception.status_code, 404)
        order_id = self.order()["id"]
        with self.assertRaises(HTTPException) as error:
            update_order_status(order_id, StatusUpdateIn(status="ACCEPTED"), user=self.other, db=self.db)
        self.assertEqual(error.exception.status_code, 404)

    def test_recommendations_are_from_active_menu_and_ai_failure_falls_back(self):
        payload = RecommendationIn(ingredients=["chicken", "rice"], meal_type="lunch", nutrition_preference="high_protein", cuisine="South Indian", diet="non_vegetarian", max_price=250)
        with patch("app.api.marketplace.settings.rate_limit_enabled", False), patch("app.api.marketplace.get_ai_provider", side_effect=RuntimeError("offline")):
            result = asyncio.run(meal_recommendations(payload, user=self.customer, db=self.db))
        self.assertFalse(result["ai_available"])
        self.assertEqual(result["source"], "active_database_menu")
        self.assertEqual([x["menu_item_id"] for x in result["recommendations"]], [self.menu.id])

    def test_recommendation_excludes_items_with_non_matching_ingredients(self):
        payload = RecommendationIn(ingredients=["oats"], meal_type="lunch", nutrition_preference="balanced", cuisine="Any cuisine", diet="Any diet", max_price=250)
        with patch("app.api.marketplace.settings.rate_limit_enabled", False), patch("app.api.marketplace.get_ai_provider", side_effect=RuntimeError("offline")):
            result = asyncio.run(meal_recommendations(payload, user=self.customer, db=self.db))
        self.assertEqual(result["recommendations"], [])

    def test_ai_recipe_uses_existing_generator_and_is_separate_from_restaurant_inventory(self):
        class Provider:
            async def generate_structured_recipe(self, prompt, system_instruction):
                self_prompt = prompt
                return object(), {"provider": "gemini"}
        payload = RecommendationIn(ingredients=["chicken", "rice"], meal_type="lunch", nutrition_preference="high_protein", cuisine="South Indian", diet="non_vegetarian", max_price=250)
        safe = SimpleNamespace(model_dump=lambda **kwargs: {"title": "AI chicken bowl", "nutrition": {"calories": 400, "protein": 30}})
        with patch("app.api.marketplace.settings.rate_limit_enabled", False), patch("app.api.marketplace.get_ai_provider", return_value=Provider()), patch("app.api.marketplace.build_anonymized_prompt", return_value=("prompt", "system")), patch("app.api.marketplace.validate_and_enrich_recipe", return_value=safe):
            result = asyncio.run(meal_recommendations(payload, user=self.customer, db=self.db))
        self.assertTrue(result["ai_available"])
        self.assertEqual(result["home_recipe"]["title"], "AI chicken bowl")
        self.assertEqual(result["recommendations"][0]["menu_item_id"], self.menu.id)

    def test_demo_seed_is_three_restaurants_and_repeat_safe(self):
        green = User(email="green@example.test", password_hash="x", full_name="Green Owner", is_active=True)
        south = User(email="south@example.test", password_hash="x", full_name="South Owner", is_active=True)
        self.db.add_all([green, south]); self.db.commit()
        values = {"SMARTMEAL_DEMO_MODE": "true", "SMARTMEAL_OWNER_PROTEIN_EMAIL": self.owner.email, "SMARTMEAL_OWNER_SOUTH_EMAIL": south.email, "SMARTMEAL_OWNER_GREEN_EMAIL": green.email}
        with patch.dict(os.environ, values), patch.object(settings, "environment", "test"):
            self.assertEqual(seed(self.db), 3)
            self.assertEqual(seed(self.db), 0)
        self.assertEqual(self.db.query(PartnerRestaurant).count(), 4)  # existing isolated fixture plus exactly three seeded demos
        self.assertEqual(self.db.query(RestaurantMenuItem).count(), 19)  # fixture item plus 18 demo menu items
        self.assertEqual(self.db.query(RestaurantMember).count(), 4)



if __name__ == "__main__":
    unittest.main()
