"""Install the isolated marketplace files and apply only verified import hooks."""
from pathlib import Path
import shutil

STAGE = Path(__file__).resolve().parent
BACKEND = Path(r"C:\Users\thota\Desktop\NutriScanAI\backend")
if not BACKEND.is_dir() or not (BACKEND / "app" / "main.py").is_file():
    raise SystemExit("Expected backend project was not found; nothing was written.")

files = [
    "app/api/marketplace.py", "app/models/marketplace.py", "app/schemas/marketplace.py",
    "app/db/seeds/seed_marketplace.py", "alembic/versions/c2d9e4a1f630_add_smartmeal_marketplace.py",
    "tests/test_marketplace.py",
]
for rel in files:
    target = BACKEND / rel
    if target.exists():
        raise SystemExit(f"Refusing to overwrite existing file: {target}")
hooks = [
    ("app/main.py", "from app.api.scanner import router as scanner_router\n"),
    ("app/main.py", "app.include_router(scanner_router)\n"),
    ("app/models/__init__.py", "from app.models.user import User\n"),
    ("alembic/env.py", "from app.models.user import User  # noqa: F401\n"),
]
for rel, anchor in hooks:
    if anchor not in (BACKEND / rel).read_text(encoding="utf-8"):
        raise SystemExit(f"Integration anchor changed in {BACKEND / rel}; nothing was written.")
for rel in files:
    target = BACKEND / rel
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(STAGE / rel, target)

def edit(rel: str, anchor: str, replacement: str) -> None:
    path = BACKEND / rel
    text = path.read_text(encoding="utf-8")
    if replacement in text:
        return
    if text.count(anchor) != 1:
        raise SystemExit(f"Integration anchor changed in {path}; new files were copied but this edit was skipped.")
    path.write_text(text.replace(anchor, replacement, 1), encoding="utf-8")

edit("app/main.py", "from app.api.scanner import router as scanner_router\n", "from app.api.scanner import router as scanner_router\nfrom app.api.marketplace import router as marketplace_router\n")
edit("app/main.py", "app.include_router(scanner_router)\n", "app.include_router(scanner_router)\napp.include_router(marketplace_router, prefix=\"/api/v1/marketplace\", tags=[\"marketplace\"])\n")
edit("app/models/__init__.py", "from app.models.user import User\n", "from app.models.user import User\nfrom app.models.marketplace import PartnerRestaurant, RestaurantMember, RestaurantMenuItem, RestaurantOrder, RestaurantOrderItem, RestaurantOrderStatusHistory, RestaurantCommissionEvent\n")
edit("alembic/env.py", "from app.models.user import User  # noqa: F401\n", "from app.models.user import User  # noqa: F401\nfrom app.models.marketplace import PartnerRestaurant, RestaurantMember, RestaurantMenuItem, RestaurantOrder, RestaurantOrderItem, RestaurantOrderStatusHistory, RestaurantCommissionEvent  # noqa: F401\n")
print("SmartMeal Marketplace files installed. Existing database was not accessed and migration was not run.")
