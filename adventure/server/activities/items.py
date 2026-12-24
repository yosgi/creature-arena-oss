"""What fits into a trainer's bag: {key: (name, most of it, text)}. It imports no story, so that
the stories can ask for it while they are being loaded."""
from activities import shop

# The field, the referee and the fishing pier spend from the same per-seat bag.
ITEMS = {
    'balls': ('精灵球', 30, '每次投球消耗 1 个，挣脱也会消耗。'),
    'bait': ('香饵', 9, '稀有收获更常见，咬钩多留一会儿，拉线时捕捉框更大。'),
    'bread': ('蜂蜜面包', 3, '步速 +50%，持续 90 秒。'),
}
# Names, limits and texts of the newer items are in shop.SHOP_ITEMS, in the same shape.
ITEMS.update(shop.SHOP_ITEMS)
