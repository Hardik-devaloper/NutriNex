"""Add isolated SmartMeal Marketplace tables; preserves all existing data."""
from typing import Sequence, Union
from alembic import op
import sqlalchemy as sa

revision: str = "c2d9e4a1f630"
down_revision: Union[str, Sequence[str], None] = "b7e2f4c9a1d0"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table("partner_restaurants",
        sa.Column("id", sa.Integer(), primary_key=True), sa.Column("slug", sa.String(80), nullable=False),
        sa.Column("name", sa.String(120), nullable=False), sa.Column("description", sa.Text(), nullable=False),
        sa.Column("cuisine", sa.String(80), nullable=False), sa.Column("location_label", sa.String(160), nullable=False),
        sa.Column("logo_url", sa.String(500)), sa.Column("is_demo", sa.Boolean(), nullable=False),
        sa.Column("is_active", sa.Boolean(), nullable=False), sa.Column("is_open", sa.Boolean(), nullable=False),
        sa.Column("delivery_enabled", sa.Boolean(), nullable=False), sa.Column("pickup_enabled", sa.Boolean(), nullable=False),
        sa.Column("prep_minutes", sa.Integer(), nullable=False), sa.Column("minimum_order_paise", sa.Integer(), nullable=False),
        sa.Column("schedule", sa.JSON(), nullable=False), sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.UniqueConstraint("slug", name="uq_partner_restaurants_slug"))
    op.create_index("ix_partner_restaurants_slug", "partner_restaurants", ["slug"], unique=True)
    op.create_index("ix_partner_restaurants_is_demo", "partner_restaurants", ["is_demo"])
    op.create_table("restaurant_members",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("restaurant_id", sa.Integer(), sa.ForeignKey("partner_restaurants.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("role", sa.String(24), nullable=False), sa.Column("is_active", sa.Boolean(), nullable=False),
        sa.UniqueConstraint("restaurant_id", "user_id", name="uq_restaurant_member"))
    op.create_index("ix_restaurant_members_restaurant_id", "restaurant_members", ["restaurant_id"])
    op.create_index("ix_restaurant_members_user_id", "restaurant_members", ["user_id"])
    op.create_table("restaurant_menu_items",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("restaurant_id", sa.Integer(), sa.ForeignKey("partner_restaurants.id", ondelete="CASCADE"), nullable=False),
        sa.Column("name", sa.String(140), nullable=False), sa.Column("description", sa.Text(), nullable=False),
        sa.Column("price_paise", sa.Integer(), nullable=False), sa.Column("ingredients", sa.JSON(), nullable=False),
        sa.Column("allergens", sa.JSON(), nullable=False), sa.Column("nutrition", sa.JSON(), nullable=False),
        sa.Column("nutrition_status", sa.String(20), nullable=False), sa.Column("diet", sa.String(24), nullable=False),
        sa.Column("meal_types", sa.JSON(), nullable=False), sa.Column("prep_minutes", sa.Integer(), nullable=False),
        sa.Column("is_available", sa.Boolean(), nullable=False), sa.Column("is_active", sa.Boolean(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), nullable=False))
    op.create_index("ix_restaurant_menu_items_restaurant_id", "restaurant_menu_items", ["restaurant_id"])
    op.create_index("ix_menu_restaurant_active", "restaurant_menu_items", ["restaurant_id", "is_active", "is_available"])
    op.create_table("restaurant_orders",
        sa.Column("id", sa.Integer(), primary_key=True), sa.Column("customer_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="RESTRICT"), nullable=False),
        sa.Column("restaurant_id", sa.Integer(), sa.ForeignKey("partner_restaurants.id", ondelete="RESTRICT"), nullable=False),
        sa.Column("idempotency_key", sa.String(100), nullable=False), sa.Column("status", sa.String(24), nullable=False),
        sa.Column("fulfillment", sa.String(16), nullable=False), sa.Column("customer_name", sa.String(100), nullable=False),
        sa.Column("customer_phone", sa.String(32), nullable=False), sa.Column("address", sa.Text()),
        sa.Column("instructions", sa.Text(), nullable=False), sa.Column("subtotal_paise", sa.Integer(), nullable=False),
        sa.Column("delivery_paise", sa.Integer(), nullable=False), sa.Column("total_paise", sa.Integer(), nullable=False),
        sa.Column("payment_method", sa.String(20), nullable=False), sa.Column("payment_status", sa.String(24), nullable=False),
        sa.Column("commission_rate_bps", sa.Integer(), nullable=False), sa.Column("commission_paise", sa.Integer(), nullable=False),
        sa.Column("commission_status", sa.String(20), nullable=False), sa.Column("rejection_reason", sa.String(300)),
        sa.Column("created_at", sa.DateTime(), nullable=False), sa.Column("updated_at", sa.DateTime(), nullable=False),
        sa.UniqueConstraint("customer_id", "idempotency_key", name="uq_order_customer_idempotency"))
    for name, col in [("customer_id", "customer_id"), ("restaurant_id", "restaurant_id"), ("status", "status")]: op.create_index(f"ix_restaurant_orders_{name}", "restaurant_orders", [col])
    op.create_index("ix_order_restaurant_status", "restaurant_orders", ["restaurant_id", "status"])
    op.create_table("restaurant_order_items",
        sa.Column("id", sa.Integer(), primary_key=True), sa.Column("order_id", sa.Integer(), sa.ForeignKey("restaurant_orders.id", ondelete="CASCADE"), nullable=False),
        sa.Column("menu_item_id", sa.Integer(), sa.ForeignKey("restaurant_menu_items.id", ondelete="SET NULL")),
        sa.Column("name_snapshot", sa.String(140), nullable=False), sa.Column("unit_price_paise", sa.Integer(), nullable=False),
        sa.Column("quantity", sa.Integer(), nullable=False), sa.Column("nutrition_snapshot", sa.JSON(), nullable=False),
        sa.Column("nutrition_status_snapshot", sa.String(20), nullable=False),
        sa.Column("ingredients_snapshot", sa.JSON(), nullable=False), sa.Column("allergens_snapshot", sa.JSON(), nullable=False))
    op.create_index("ix_restaurant_order_items_order_id", "restaurant_order_items", ["order_id"])
    op.create_table("restaurant_order_status_history",
        sa.Column("id", sa.Integer(), primary_key=True), sa.Column("order_id", sa.Integer(), sa.ForeignKey("restaurant_orders.id", ondelete="CASCADE"), nullable=False),
        sa.Column("actor_user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="RESTRICT"), nullable=False),
        sa.Column("from_status", sa.String(24)), sa.Column("to_status", sa.String(24), nullable=False),
        sa.Column("reason", sa.String(300)), sa.Column("created_at", sa.DateTime(), nullable=False))
    op.create_index("ix_restaurant_order_status_history_order_id", "restaurant_order_status_history", ["order_id"])
    op.create_index("ix_restaurant_order_status_history_actor_user_id", "restaurant_order_status_history", ["actor_user_id"])
    op.create_table("restaurant_commission_events",
        sa.Column("id", sa.Integer(), primary_key=True), sa.Column("order_id", sa.Integer(), sa.ForeignKey("restaurant_orders.id", ondelete="RESTRICT"), nullable=False),
        sa.Column("event_key", sa.String(80), nullable=False), sa.Column("event_type", sa.String(24), nullable=False),
        sa.Column("amount_paise", sa.Integer(), nullable=False), sa.Column("rate_bps", sa.Integer(), nullable=False),
        sa.Column("created_at", sa.DateTime(), nullable=False), sa.UniqueConstraint("order_id", "event_key", name="uq_commission_event"))
    op.create_index("ix_restaurant_commission_events_order_id", "restaurant_commission_events", ["order_id"])


def downgrade() -> None:
    op.drop_index("ix_restaurant_commission_events_order_id", table_name="restaurant_commission_events")
    op.drop_table("restaurant_commission_events")
    op.drop_index("ix_restaurant_order_status_history_actor_user_id", table_name="restaurant_order_status_history")
    op.drop_index("ix_restaurant_order_status_history_order_id", table_name="restaurant_order_status_history")
    op.drop_table("restaurant_order_status_history")
    op.drop_index("ix_restaurant_order_items_order_id", table_name="restaurant_order_items")
    op.drop_table("restaurant_order_items")
    op.drop_index("ix_order_restaurant_status", table_name="restaurant_orders")
    for name in ("status", "restaurant_id", "customer_id"): op.drop_index(f"ix_restaurant_orders_{name}", table_name="restaurant_orders")
    op.drop_table("restaurant_orders")
    op.drop_index("ix_menu_restaurant_active", table_name="restaurant_menu_items")
    op.drop_index("ix_restaurant_menu_items_restaurant_id", table_name="restaurant_menu_items")
    op.drop_table("restaurant_menu_items")
    op.drop_index("ix_restaurant_members_user_id", table_name="restaurant_members")
    op.drop_index("ix_restaurant_members_restaurant_id", table_name="restaurant_members")
    op.drop_table("restaurant_members")
    op.drop_index("ix_partner_restaurants_is_demo", table_name="partner_restaurants")
    op.drop_index("ix_partner_restaurants_slug", table_name="partner_restaurants")
    op.drop_table("partner_restaurants")
