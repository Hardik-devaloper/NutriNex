from datetime import datetime, timezone
from typing import Any, Optional

from sqlalchemy import Boolean, DateTime, ForeignKey, Index, Integer, JSON, String, Text, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base


def utcnow() -> datetime:
    return datetime.now(timezone.utc).replace(tzinfo=None)


class PartnerRestaurant(Base):
    __tablename__ = "partner_restaurants"
    id: Mapped[int] = mapped_column(primary_key=True)
    slug: Mapped[str] = mapped_column(String(80), unique=True, index=True)
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    description: Mapped[str] = mapped_column(Text, default="", nullable=False)
    cuisine: Mapped[str] = mapped_column(String(80), nullable=False)
    location_label: Mapped[str] = mapped_column(String(160), default="", nullable=False)
    logo_url: Mapped[Optional[str]] = mapped_column(String(500))
    is_demo: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False, index=True)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    is_open: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    delivery_enabled: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    pickup_enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    prep_minutes: Mapped[int] = mapped_column(Integer, default=25, nullable=False)
    minimum_order_paise: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    schedule: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow, nullable=False)
    menu_items: Mapped[list["RestaurantMenuItem"]] = relationship(back_populates="restaurant", cascade="all, delete-orphan")
    members: Mapped[list["RestaurantMember"]] = relationship(back_populates="restaurant", cascade="all, delete-orphan")


class RestaurantMember(Base):
    __tablename__ = "restaurant_members"
    __table_args__ = (UniqueConstraint("restaurant_id", "user_id", name="uq_restaurant_member"),)
    id: Mapped[int] = mapped_column(primary_key=True)
    restaurant_id: Mapped[int] = mapped_column(ForeignKey("partner_restaurants.id", ondelete="CASCADE"), index=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    role: Mapped[str] = mapped_column(String(24), default="owner", nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    restaurant: Mapped[PartnerRestaurant] = relationship(back_populates="members")


class RestaurantMenuItem(Base):
    __tablename__ = "restaurant_menu_items"
    __table_args__ = (Index("ix_menu_restaurant_active", "restaurant_id", "is_active", "is_available"),)
    id: Mapped[int] = mapped_column(primary_key=True)
    restaurant_id: Mapped[int] = mapped_column(ForeignKey("partner_restaurants.id", ondelete="CASCADE"), index=True)
    name: Mapped[str] = mapped_column(String(140), nullable=False)
    description: Mapped[str] = mapped_column(Text, default="", nullable=False)
    price_paise: Mapped[int] = mapped_column(Integer, nullable=False)
    ingredients: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)
    allergens: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)
    nutrition: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict, nullable=False)
    nutrition_status: Mapped[str] = mapped_column(String(20), default="estimated", nullable=False)
    diet: Mapped[str] = mapped_column(String(24), default="vegetarian", nullable=False)
    meal_types: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)
    prep_minutes: Mapped[int] = mapped_column(Integer, default=20, nullable=False)
    is_available: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow, onupdate=utcnow, nullable=False)
    restaurant: Mapped[PartnerRestaurant] = relationship(back_populates="menu_items")


class RestaurantOrder(Base):
    __tablename__ = "restaurant_orders"
    __table_args__ = (UniqueConstraint("customer_id", "idempotency_key", name="uq_order_customer_idempotency"), Index("ix_order_restaurant_status", "restaurant_id", "status"))
    id: Mapped[int] = mapped_column(primary_key=True)
    customer_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="RESTRICT"), index=True)
    restaurant_id: Mapped[int] = mapped_column(ForeignKey("partner_restaurants.id", ondelete="RESTRICT"), index=True)
    idempotency_key: Mapped[str] = mapped_column(String(100), nullable=False)
    status: Mapped[str] = mapped_column(String(24), default="PLACED", nullable=False, index=True)
    fulfillment: Mapped[str] = mapped_column(String(16), default="pickup", nullable=False)
    customer_name: Mapped[str] = mapped_column(String(100), nullable=False)
    customer_phone: Mapped[str] = mapped_column(String(32), default="", nullable=False)
    address: Mapped[Optional[str]] = mapped_column(Text)
    instructions: Mapped[str] = mapped_column(Text, default="", nullable=False)
    subtotal_paise: Mapped[int] = mapped_column(Integer, nullable=False)
    delivery_paise: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    total_paise: Mapped[int] = mapped_column(Integer, nullable=False)
    payment_method: Mapped[str] = mapped_column(String(20), default="demo", nullable=False)
    payment_status: Mapped[str] = mapped_column(String(24), default="DEMO_AUTHORIZED", nullable=False)
    commission_rate_bps: Mapped[int] = mapped_column(Integer, default=1000, nullable=False)
    commission_paise: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    commission_status: Mapped[str] = mapped_column(String(20), default="pending", nullable=False)
    rejection_reason: Mapped[Optional[str]] = mapped_column(String(300))
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow, onupdate=utcnow, nullable=False)
    items: Mapped[list["RestaurantOrderItem"]] = relationship(back_populates="order", cascade="all, delete-orphan")
    history: Mapped[list["RestaurantOrderStatusHistory"]] = relationship(back_populates="order", cascade="all, delete-orphan")
    commission_events: Mapped[list["RestaurantCommissionEvent"]] = relationship(cascade="all, delete-orphan")
    restaurant: Mapped[PartnerRestaurant] = relationship()


class RestaurantOrderItem(Base):
    __tablename__ = "restaurant_order_items"
    id: Mapped[int] = mapped_column(primary_key=True)
    order_id: Mapped[int] = mapped_column(ForeignKey("restaurant_orders.id", ondelete="CASCADE"), index=True)
    menu_item_id: Mapped[Optional[int]] = mapped_column(ForeignKey("restaurant_menu_items.id", ondelete="SET NULL"))
    name_snapshot: Mapped[str] = mapped_column(String(140), nullable=False)
    unit_price_paise: Mapped[int] = mapped_column(Integer, nullable=False)
    quantity: Mapped[int] = mapped_column(Integer, nullable=False)
    nutrition_snapshot: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict, nullable=False)
    nutrition_status_snapshot: Mapped[str] = mapped_column(String(20), default="estimated", nullable=False)
    ingredients_snapshot: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)
    allergens_snapshot: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)
    order: Mapped[RestaurantOrder] = relationship(back_populates="items")


class RestaurantOrderStatusHistory(Base):
    __tablename__ = "restaurant_order_status_history"
    id: Mapped[int] = mapped_column(primary_key=True)
    order_id: Mapped[int] = mapped_column(ForeignKey("restaurant_orders.id", ondelete="CASCADE"), index=True)
    actor_user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="RESTRICT"), index=True)
    from_status: Mapped[Optional[str]] = mapped_column(String(24))
    to_status: Mapped[str] = mapped_column(String(24), nullable=False)
    reason: Mapped[Optional[str]] = mapped_column(String(300))
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow, nullable=False)
    order: Mapped[RestaurantOrder] = relationship(back_populates="history")


class RestaurantCommissionEvent(Base):
    __tablename__ = "restaurant_commission_events"
    __table_args__ = (UniqueConstraint("order_id", "event_key", name="uq_commission_event"),)
    id: Mapped[int] = mapped_column(primary_key=True)
    order_id: Mapped[int] = mapped_column(ForeignKey("restaurant_orders.id", ondelete="RESTRICT"), index=True)
    event_key: Mapped[str] = mapped_column(String(80), nullable=False)
    event_type: Mapped[str] = mapped_column(String(24), nullable=False)
    amount_paise: Mapped[int] = mapped_column(Integer, nullable=False)
    rate_bps: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow, nullable=False)
