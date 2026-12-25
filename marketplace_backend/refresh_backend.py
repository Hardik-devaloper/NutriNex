"""Refresh marketplace-owned files after follow-up feature edits; refuse unknown files."""
from pathlib import Path
import shutil

ROOT = Path(__file__).resolve().parent
BACKEND = Path(r"C:\Users\thota\Desktop\NutriScanAI\backend")
owned = {
    "app/api/marketplace.py": "@router.post(\"/meal-recommendations\")",
    "app/models/marketplace.py": "class PartnerRestaurant(Base):",
    "app/schemas/marketplace.py": "class OrderCreateIn(BaseModel):",
    "app/db/seeds/seed_marketplace.py": "SMARTMEAL_DEMO_MODE=true",
    "alembic/versions/c2d9e4a1f630_add_smartmeal_marketplace.py": 'revision: str = "c2d9e4a1f630"',
    "tests/test_marketplace.py": "class SmartMealMarketplaceTests(unittest.TestCase):",
}
for rel, marker in owned.items():
    target = BACKEND / rel
    if not target.is_file() or marker not in target.read_text(encoding="utf-8"):
        raise SystemExit(f"Refusing to overwrite unexpected backend file: {target}")
for rel in owned:
    shutil.copy2(ROOT / rel, BACKEND / rel)
print("Updated only the six SmartMeal-owned backend files.")
