from typing import Literal
from pydantic import BaseModel, ConfigDict, Field


class OrderLineIn(BaseModel):
    menu_item_id: int = Field(gt=0)
    quantity: int = Field(ge=1, le=20)


class OrderCreateIn(BaseModel):
    restaurant_id: int = Field(gt=0)
    idempotency_key: str = Field(min_length=8, max_length=100)
    fulfillment: Literal["pickup", "delivery"] = "pickup"
    payment_method: Literal["demo"] = "demo"
    customer_name: str | None = Field(default=None, min_length=1, max_length=100)
    customer_phone: str = Field(default="", max_length=32)
    address: str | None = Field(default=None, max_length=500)
    instructions: str = Field(default="", max_length=500)
    items: list[OrderLineIn] = Field(min_length=1, max_length=30)


class StatusUpdateIn(BaseModel):
    status: Literal["ACCEPTED", "PREPARING", "READY_FOR_PICKUP", "OUT_FOR_DELIVERY", "DELIVERED", "REJECTED"]
    reason: str | None = Field(default=None, max_length=300)


class RecommendationIn(BaseModel):
    ingredients: list[str] = Field(min_length=1, max_length=25)
    meal_type: str = Field(default="lunch", max_length=24)
    nutrition_preference: str = Field(default="balanced", max_length=32)
    cuisine: str = Field(default="Any cuisine", max_length=80)
    diet: str = Field(default="Any diet", max_length=24)
    max_price: int = Field(default=500, ge=0, le=100000)


class MenuAvailabilityIn(BaseModel):
    is_available: bool


class MenuPriceIn(BaseModel):
    price_paise: int = Field(ge=1, le=10000000)


class RefundIn(BaseModel):
    reason: str = Field(min_length=3, max_length=300)


class OrderOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: int
    status: str
    fulfillment: str
    subtotal_paise: int
    delivery_paise: int
    total_paise: int
    payment_status: str
    commission_paise: int
