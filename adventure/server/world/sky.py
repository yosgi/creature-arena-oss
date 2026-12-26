"""The weather cycle: which weather a moment has. Pure tables and arithmetic."""

SKY = ['晴', '薄雾', '晴', '小雨', '晴', '雷雨']
# Real seconds of each weather. One cycle lasts 45 minutes and is mostly clear; mist, light rain
# and thunderstorms get five minutes each, and light rain only falls in every other cycle
# (RAIN_TURN).
SKY_SPAN = [600, 300, 600, 300, 600, 300]
# What the light-rain slot becomes over four cycles. The heavier shower follows the same rules as
# light rain.
RAIN_TURN = ['小雨', '晴', '阵雨', '晴']


def weather_at(seconds):
    """Position in the weather cycle -> (cycle, slot, weather)."""
    cycle, left = divmod(seconds, sum(SKY_SPAN))
    k = 0
    while left >= SKY_SPAN[k]:
        left -= SKY_SPAN[k]
        k += 1
    return int(cycle), k, RAIN_TURN[int(cycle)%4] if SKY[k] == '小雨' else SKY[k]



RAIN = {'小雨', '阵雨', '雷雨'}
SKY_START = 480  # A new save starts at 08:00, right at the start of the first clear spell
