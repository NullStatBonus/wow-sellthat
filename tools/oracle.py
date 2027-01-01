#!/usr/bin/env python3
"""Second, independent implementation of openspec/specs/profit-rules (exact rational arithmetic).

It shares no code with shared/Model/Rules.lua. `python3 tools/oracle.py` writes
tests/fixtures/rule_vectors.lua: edge cases from the spec plus seeded random cases. tests/test_rules.lua
checks Rules.lua against every vector. Change the spec, then this file, then Rules.lua, in that order.
"""
from fractions import Fraction
from math import floor, ceil
import random
import sys

MAX = 2 ** 53
CUT = {"faction": 500, "neutral": 1500}
DUR = {2: 500, 8: 2000, 24: 6000}
MULT = {"faction": 1, "neutral": 5}


def is_copper(x):
    return isinstance(x, int) and not isinstance(x, bool) and 0 <= x < MAX


def cut_ceil(sale, bp):
    if not is_copper(sale) or not (is_copper(bp) and bp <= 10000):
        return None
    return ceil(Fraction(sale * bp, 10000))


def cut_rate(house):
    return (CUT[house], False) if house in CUT else (1500, True)


def deposit(vendor, qty, hours, house, min_dep=100):
    if not is_copper(vendor) or not (is_copper(qty) and qty >= 1) or hours not in DUR:
        return None
    d = ceil(Fraction(vendor * qty * DUR[hours] * MULT.get(house, 5), 10000))
    return max(d, min_dep)


def median(vals):
    v = sorted(vals)
    n = len(v)
    if n == 0:
        return None
    if n % 2:
        return v[n // 2]
    return floor(Fraction(v[n // 2 - 1] + v[n // 2], 2))


def junk_signal(days, vendor, bp):
    # Independent exact arithmetic, default settings. days[i] is age i: a flat sequence of ask/quantity pairs,
    # False for a day without a search. A malformed day is not observed.
    def valid(row):
        return row is not False and len(row) % 2 == 0 and all(is_copper(x) and x >= 1 for x in row)

    seen = [(age, row) for age, row in enumerate(days[:14]) if valid(row)]
    full = [(age, row) for age, row in seen if len(row) >= 6 and sum(row[1::2]) >= 5]
    if len(full) < 5:
        return "thin"
    center = median([median(row[::2]) for _, row in full])

    def near(p):
        return abs(p - center) * 10 <= 3 * center

    def gain_of(row):
        ask = median(row[::2])
        return ask - cut_ceil(ask, bp) - vendor

    outcomes = []
    for age, row in full:
        sizes = [q for p, q in zip(row[::2], row[1::2]) if near(p)]
        if len(sizes) < 3 or sum(sizes) < 5 or not near(median(row[::2])):
            continue
        gain = gain_of(row)
        kind = "market" if gain >= 500 and gain * 5 >= vendor else "vendor" if gain < 0 else "thin"
        outcomes.append((age, kind))
    required = max(5, ceil(Fraction(3 * len(seen), 5)))
    high = [age for age, kind in outcomes if kind == "market"]
    if len(high) >= required and min(high) <= 7 and gain_of(full[0][1]) >= 0:
        return "market"
    low = [age for age, kind in outcomes if kind == "vendor"]
    if 0 in low and len(low) >= required:
        return "vendor"
    return "thin"


def no_value(sources, today, vendor, bp):
    """spec "No auction value proof": True, False or (None, reason)."""
    if not is_copper(today) or not (is_copper(vendor) and vendor > 0):
        return (None, "unknown input")
    bp = 500 if bp is None else bp
    if not (is_copper(bp) and bp <= 10000):
        return (None, "unknown input")
    if any(s is False for s in sources):
        return (None, "source failed")
    if any(not (is_copper(d) and is_copper(c) and c > 0) for s in sources for d, c in s):
        return (None, "unknown input")
    counted = [[(d, c) for d, c in s if 0 <= today - d <= 7] for s in sources]
    daily = {}
    for s in counted:
        for d, c in s:
            daily[d] = max(c, daily.get(d, 0))
    if not daily:
        return (None, "no quote")
    if len(daily) < 2:
        return (None, "one price day")

    def under(p):
        return p - cut_ceil(p, bp) <= vendor

    newest = [max(s)[1] for s in counted if s]
    return (all(under(p) for p in newest) and under(median(list(daily.values()))), None)


def clear_value(sources, today, vendor, bp, min_profit=500, margin_pct=20):
    """spec "Clear auction value": True, False or (None, reason)."""
    if not is_copper(today) or not (is_copper(vendor) and vendor > 0):
        return (None, "unknown input")
    bp = 1500 if bp is None else bp
    if not (is_copper(bp) and bp <= 10000 and is_copper(min_profit) and min_profit > 0
            and is_copper(margin_pct) and margin_pct <= 1000):
        return (None, "unknown input")
    if any(s is False for s in sources):
        return (None, "source failed")
    if any(not (is_copper(d) and is_copper(c) and c > 0) for s in sources for d, c in s):
        return (None, "unknown input")
    counted = [{d: max(c for e, c in s if e == d) for d, c in s if 0 <= today - d <= 7} for s in sources]
    days = set().union(*counted) if counted else set()
    if not days:
        return (None, "no quote")

    def clears(p):
        gain = p - cut_ceil(p, bp) - vendor
        return gain >= min_profit and gain * 100 >= vendor * margin_pct

    newest = min(s[max(s)] for s in counted if s)
    daily = [max(s[d] for s in counted if d in s) for d in days]
    return (clears(newest) and clears(median(daily)), None)


def prior_sale_rate(spd_milli, listed_qty):
    """spec "Expected deposit burn": conservative prior posting sale rate, or None."""
    if not (is_copper(spd_milli) and spd_milli >= 100):
        return None
    if not is_copper(listed_qty):
        return None
    return min(5000, max(500, spd_milli * 10 // max(1, listed_qty)))


def normalize(obs):
    by = {}
    for day, c in obs:
        if is_copper(day) and is_copper(c) and c > 0:
            by[day] = c
    return sorted(by.items())


def current(obs, today, max_age=1):
    lst = [o for o in normalize(obs) if o[0] <= today]
    if not lst:
        return (None, "no data")
    day, c = lst[-1]
    if today - day > max_age:
        return (None, "stale")
    return (c, today - day)


def trend(obs, today, window=14, min_points=3):
    vals = [c for d, c in normalize(obs) if today - window < d <= today]
    if len(vals) < min_points:
        return (None, "few points")
    return (median(vals), len(vals))


TOO_BIG = 9 * 10 ** 10  # a daily value at or above this makes the robust trend unknown ("too large")
BUY_RATIO = Fraction(70, 100)
MAX_SPREAD = Fraction(35, 100)


def daily_values(obs):
    """One value per day: the median of that day's observations (floor of the mean of the middle two)."""
    by = {}
    for day, c in obs:
        if is_copper(day) and is_copper(c) and c > 0:
            by.setdefault(day, []).append(c)
    return sorted((d, median(v)) for d, v in by.items())


def robust(obs, today, window=14, min_days=5):
    """The robust trend with exact rationals. Returns dict(want, why, days, kept, spreadBp, lo, hi)."""
    if not is_copper(today):
        return dict(want=None, why="unknown day")
    if not (is_copper(window) and window >= 1 and is_copper(min_days) and min_days >= 1):
        return dict(want=None, why="bad window")
    vals = [c for d, c in daily_values(obs) if today - window < d <= today]
    if any(v >= TOO_BIG for v in vals):
        return dict(want=None, why="too large")
    if not vals:
        return dict(want=None, why="few points", days=0, kept=0)
    m = median(vals)
    mad = median([abs(v - m) for v in vals])
    s = max(Fraction(14826, 10000) * mad, Fraction(5, 100) * m)
    keep = sorted(v for v in vals if abs(v - m) <= 3 * s)
    p25 = keep[max(0, (len(keep) + 3) // 4 - 1)] if keep else None
    info = dict(days=len(vals), kept=len(keep), spreadBp=ceil(s / m * 10000), lo=min(keep), hi=max(keep), p25=p25)
    if len(keep) < min_days:
        return dict(want=None, why="few points", **info)
    return dict(want=median(keep), why=None, **info)


def buy_route(buy, age, trend, spread_bp, vendor, cut_bp, min_margin_bp=None, spd_milli=None, kept_days=None, p25=None):
    """(route, sellUnit, cutBp) or (None, reason, None): market route (margin-driven for >=1/day, 70% for slow,
    25th-pct resale for 35-50% spread with >=5/day & >=7 days) or vendor route."""
    if not is_price(buy):
        return (None, "unknown buy price", None)
    if age != 0:
        return (None, "buy price not from today", None)
    market = None
    sell_target = None
    why = None
    if trend is None:
        why = "no trend"
    elif not is_price(trend):
        why = "bad trend"
    elif not is_copper(spread_bp):
        why = "unknown spread"
    elif Fraction(spread_bp, 10000) <= MAX_SPREAD:
        sell_target = trend
    elif (spread_bp <= 5000 and is_copper(spd_milli) and spd_milli >= 5000
          and is_copper(kept_days) and kept_days >= 7 and is_price(p25)):
        sell_target = min(trend, p25)
    else:
        why = "volatile"

    if sell_target is not None:
        if not (is_copper(cut_bp) and cut_bp <= 10000):
            why = "bad rate"
        else:
            net_sell = sell_target - cut_ceil(sell_target, cut_bp)
            if is_copper(min_margin_bp) and min_margin_bp <= 100000 and is_copper(spd_milli) and spd_milli >= 1000:
                denom = 10000 + min_margin_bp + 500
                max_buy = (net_sell * 10000) // denom
                if buy > max_buy:
                    why = "above buy limit"
                else:
                    market = net_sell
            else:
                if Fraction(buy) > BUY_RATIO * sell_target:
                    why = "above 70% of trend"
                else:
                    market = net_sell

    if is_copper(vendor) and vendor > buy and (market is None or vendor >= market):
        return ("vendor", vendor, 0)
    if market is not None:
        return ("market", sell_target, cut_bp)
    return (None, why, None)


def vendor_qty(tier, lots, affordable):
    limit = min(20, affordable, 1 if tier is None else tier)
    if lots is None:
        return limit
    return max((qty for qty in lots if 0 < qty <= limit), default=0)


def batch_qty(listed_qty=None, spd_milli=None, depth20=None, max_days=2, max_batch=20, min_tier_qty=None, bait=False):
    """Conservative executable batch size (spec 'Executable batch quantity')."""
    if bait is True:
        cap = min_tier_qty if (is_copper(min_tier_qty) and min_tier_qty > 0) else 1
        return min(2, cap)
    if not (is_copper(spd_milli) and spd_milli >= 1000):
        return 1
    md = 2 if max_days is None else max_days
    mb = 20 if max_batch is None else max_batch
    if not (isinstance(md, int) and not isinstance(md, bool) and 1 <= md <= 30):
        return 1
    if not (isinstance(mb, int) and not isinstance(mb, bool) and 1 <= mb <= 1000):
        return 1
    if is_copper(min_tier_qty) and min_tier_qty > 0:
        avail = min_tier_qty
    elif is_copper(depth20) and depth20 > 0:
        avail = depth20
    elif is_copper(listed_qty) and listed_qty > 0:
        avail = listed_qty
    else:
        avail = 1
    liq = max(1, (spd_milli * md) // 1000)
    return max(1, min(avail, liq, mb))


def rising_trend(obs, today, spd_milli, listed_qty, min_gain_bp=1500, max_days_supply=3, min_margin_bp=1000, cut_bp=500, max_target_unit=None):
    """Rising-trend momentum buy (spec 'Rising-trend momentum buy')."""
    if not is_copper(today):
        return (None, None, None, "unknown day")
    if not is_copper(spd_milli):
        return (None, None, None, "unknown speed")
    if not (is_copper(listed_qty) and listed_qty >= 1):
        return (None, None, None, "unknown supply")
    mg = 1500 if min_gain_bp is None else min_gain_bp
    mds = 3 if max_days_supply is None else max_days_supply
    mm = 1000 if min_margin_bp is None else min_margin_bp
    cb = 500 if cut_bp is None else cut_bp
    if not (is_copper(cb) and cb < 10000) or not (is_copper(mm) and mm <= 100000) or not (is_copper(mg) and mg >= 1):
        return (None, None, None, "bad rate")
    if not (isinstance(mds, int) and not isinstance(mds, bool) and 1 <= mds <= 30):
        return (None, None, None, "bad days")
    vals = [(d, c) for d, c in daily_values(obs) if today - 13 <= d <= today]
    if any(c >= TOO_BIG for _, c in vals):
        return (None, None, None, "too large")
    if len(vals) < 7:
        return (False, None, None, "few points")
    if vals[-1][0] != today:
        return (False, None, None, "buy price not from today")
    prices = [c for _, c in vals]
    early, recent = prices[:-3], prices[-3:]
    early_med = median(early)
    recent_med = median(recent)
    cur = prices[-1]
    if recent_med <= early_med:
        return (False, None, None, "not rising")
    gbp = margin(recent_med - early_med, early_med)
    if gbp is None or gbp < mg:
        return (False, None, None, "not rising")
    if not (recent[0] > early_med and recent[1] > early_med and recent[2] > early_med):
        return (False, None, None, "not rising")
    if cur < (recent_med * 9500) // 10000:
        return (False, None, None, "reversing")
    start_i = max(1, len(prices) - 6)
    for i in range(start_i, len(prices)):
        if prices[i] > prices[i - 1] * 2:
            return (False, None, None, "price spike")
    if cur * 10 > early_med * 25:
        return (False, None, None, "price spike")
    if spd_milli < 1000:
        return (False, None, None, "slow seller")
    max_sup = max(1, (spd_milli * mds) // 1000)
    if listed_qty > max_sup:
        return (False, None, None, "supply wall")
    need = cur + ceil(Fraction(cur * mm, 10000))
    if need * 10000 >= MAX:
        return (None, None, None, "too large")
    target = ceil(Fraction(need * 10000, 10000 - cb))
    max_obs = max(prices)
    if is_price(max_target_unit) and max_target_unit < max_obs:
        max_obs = max_target_unit
    if max_obs < target:
        return (False, None, None, "no observed upside")
    return (True, target, gbp, None)


def reset_projection(listings, target_unit, house=None, trend_unit=None, wall_price=None):
    """Market reset projection (spec 'Market reset projection')."""
    if not isinstance(listings, (list, tuple)):
        return (None, "no args")
    if not is_price(target_unit):
        return (None, "unknown target price")
    eff = target_unit
    if is_price(trend_unit) and trend_unit < eff:
        eff = trend_unit
    if is_price(wall_price) and wall_price < eff:
        eff = wall_price
    cb, worst = cut_rate(house)
    cut = cut_ceil(eff, cb)
    net_unit = eff - cut
    if net_unit <= 0:
        return (None, "no net price")
    units_to_buy = 0
    reset_cost = 0
    wall_units = 0
    seen_tiers = set()
    for row in listings:
        if not isinstance(row, (list, tuple)) or len(row) < 2:
            continue
        p, q = row[0], row[1]
        if is_price(p) and is_copper(q) and q >= 1:
            if p < eff:
                line, why = mul(p, q)
                if line is None or units_to_buy + q >= MAX or reset_cost + line >= MAX:
                    return (None, "too large")
                units_to_buy += q
                reset_cost += line
            else:
                if wall_units + q >= MAX:
                    return (None, "too large")
                wall_units += q
                seen_tiers.add(p)
    if units_to_buy == 0:
        return (None, "nothing below target")
    be, _ = unit_ceil(reset_cost, net_unit)
    gross_net, why = mul(net_unit, units_to_buy)
    if gross_net is None:
        return (None, "too large")
    proj_profit = gross_net - reset_cost
    wall_tiers = len(seen_tiers)
    s80, _ = share(units_to_buy, 8000)
    s60, _ = share(units_to_buy, 6000)
    if be > s80 or wall_tiers >= 5 or wall_units - units_to_buy >= units_to_buy:
        risk = "high"
    elif be > s60 or wall_tiers >= 2:
        risk = "medium"
    else:
        risk = "low"
    return (dict(effectiveTarget=eff, unitsToBuy=units_to_buy, resetCost=reset_cost, netUnit=net_unit,
                 cutBp=cb, worstCaseHouse=worst, breakEvenUnits=be, projectedProfit=proj_profit,
                 competitorWallTiers=wall_tiers, competitorWallUnits=wall_units, risk=risk), None)


def margin(profit, bt):
    """floor(profit × 10000 / bt), exact; unknown when bt is 0 or |margin| ≥ 2^53."""
    if bt == 0:
        return None
    m = floor(Fraction(profit * 10000, bt))
    return m if -MAX < m < MAX else None


def sell(expected, basis, source, qty, bp):
    cut = cut_ceil(expected, bp)
    net = expected - cut
    profit = (net - basis) * qty
    bt = basis * qty
    return dict(netUnit=net, cutUnit=cut, profit=profit, basisTotal=bt, marginBp=margin(profit, bt),
                vendorIsBetter=(source == "vendor" and net <= basis))


def flip(buy, sell_unit, qty, bp, burn=0):
    cut = cut_ceil(sell_unit, bp)
    net = sell_unit - cut
    profit = (net - buy) * qty - burn
    bt = buy * qty
    return dict(netUnit=net, cutUnit=cut, profit=profit, basisTotal=bt,
                marginBp=margin(profit, bt))


def posting(buyout, basis, qty, bp):
    """(dict, None) or (None, reason). basis × qty is a checked product; the profit must be in range."""
    cut = cut_ceil(buyout, bp)
    bt, why = mul(basis, qty)
    if bt is None:
        return (None, "too large")
    profit = buyout - cut - bt
    if not is_int(profit):
        return (None, "too large")
    return (dict(cut=cut, net=buyout - cut, profit=profit), None)


def realized(bid, cons, basis, qty):
    """Realized sale from an invoice: (dict, None) or (None, reason)."""
    if not is_copper(bid) or not is_copper(cons) or cons > bid:
        return (None, "bad invoice")
    if not is_copper(basis):
        return (None, "unknown basis")
    if not (is_copper(qty) and qty >= 1):
        return (None, "bad quantity")
    bt, why = mul(basis, qty)
    if bt is None:
        return (None, "too large")
    net = bid - cons
    if not is_int(net - bt):
        return (None, "too large")
    return (dict(net=net, profit=net - bt), None)


def is_int(x):
    return isinstance(x, int) and not isinstance(x, bool) and -MAX < x < MAX


def is_price(x):
    return is_copper(x) and x > 0


def mul(unit, qty):
    """unit × qty; (value, None) or (None, reason)."""
    if not is_copper(unit):
        return (None, "unknown amount")
    if not is_copper(qty):
        return (None, "bad quantity")
    p = unit * qty
    if p >= MAX:
        return (None, "too large")
    return (p, None)


def unit_ceil(total, qty):
    """ceil(total / qty): a recorded cost is never below what was paid."""
    if not is_copper(total):
        return (None, "unknown amount")
    if not (is_copper(qty) and qty >= 1):
        return (None, "bad quantity")
    return (ceil(Fraction(total, qty)), None)


def share(copper, bp):
    """floor(copper × bp / 10000), bp clamped to 0..10000: a budget is never overstated.
    The rate is any finite integer (a Python int; floats, infinities and NaN are not), clamped."""
    if not is_copper(copper):
        return (None, "unknown amount")
    if not (isinstance(bp, int) and not isinstance(bp, bool)):
        return (None, "bad rate")
    bp = min(max(bp, 0), 10000)
    return (floor(Fraction(copper * bp, 10000)), None)


def expected(cur, trend, cur_day=None, purchase_day=None):
    """(unit, provisional, currentIgnored) or (None, reason, currentIgnored)."""
    if not is_price(cur):
        return (None, "no current price", False)
    if trend is not None and not is_price(trend):
        return (None, "bad trend", False)
    if purchase_day is not None:
        if not is_copper(purchase_day):
            return (None, "bad purchase day", False)
        if not is_copper(cur_day):
            return (None, "unknown price day", False)
        if cur_day <= purchase_day:
            if trend is None:
                return (None, "no price since purchase", True)
            return (trend, False, True)
    if trend is None:
        return (cur, True, False)
    return (min(cur, trend), False, False)


def qualifies(profit, bt, min_profit=10000, min_bp=3000):
    if profit < min_profit:
        return False
    if bt == 0:
        return True
    return Fraction(profit, bt) >= Fraction(min_bp, 10000)


VENDOR_MIN_PROFIT = 1


def qualifies_vendor(profit, min_profit=None):
    if not (isinstance(profit, int) and not isinstance(profit, bool) and -MAX < profit < MAX):
        return False, "no projection"
    mp = VENDOR_MIN_PROFIT if min_profit is None else min_profit
    if not is_copper(mp):
        return False, "bad thresholds"
    if profit <= 0:
        return False, "no profit"
    if profit < mp:
        return False, "below minimum profit"
    return True, None


def suggest(cur, trend, basis, qty, goal, vendor, bp, reset_cap=None):
    """Suggested price (spec "Suggested price"): dict(act="post"|"hold"|None, unit, floor, total, why)."""
    def no(why):
        return dict(act=None, unit=None, floor=None, total=None, why=why)
    if not is_price(cur):
        return no("no current price")
    if not is_price(trend):
        return no("no trend")
    if not is_copper(basis):
        return no("unknown basis")
    if not is_copper(goal):
        return no("unknown goal")
    if not (is_copper(qty) and qty >= 1):
        return no("bad quantity")
    if not (is_copper(bp) and bp < 10000):
        return no("bad rate")
    if cur * 20 >= MAX or trend * 17 >= MAX:
        return no("too large")
    if cur * 20 < trend * 17:
        return dict(act="hold", unit=None, floor=None, total=None, why="below 85% of trend")
    need = basis + ceil(Fraction(goal, qty))
    if need * 10000 >= MAX:
        return no("too large")
    floor_ = max(ceil(Fraction(need * 10000, 10000 - bp)), vendor if is_copper(vendor) else 0, 1)
    cap = reset_cap if (is_price(reset_cap) and reset_cap > trend) else trend
    if floor_ > cap:
        return dict(act="hold", unit=None, floor=floor_, total=None, why="floor above trend")
    unit = max(min(cur - 1, cap), floor_)
    if unit * qty >= MAX:
        return no("too large")
    return dict(act="post", unit=unit, floor=floor_, total=unit * qty, why=None)


def skip_bait(rows, cur):
    """Bait listing (spec "Bait listing"): (next price, units at the bait price) or (None, None)."""
    if not rows or len(rows) % 2 or not all(is_price(x) for x in rows):
        return None, None
    book = {}
    for price, units in zip(rows[::2], rows[1::2]):
        book[price] = book.get(price, 0) + units
    levels = sorted(book)
    if levels[0] != cur or book[levels[0]] > 2 or len(levels) < 2:
        return None, None
    if Fraction(levels[1], levels[0]) < Fraction(5, 4):
        return None, None
    return levels[1], book[levels[0]]


def price_days(obs, today):
    if not is_copper(today):
        return (None, "unknown day")
    return (len({d for d, _ in normalize(obs) if today - 13 <= d <= today}), None)


def speed(price_days_, sold, ended, min_days=None, outside=None):
    """Sale speed gate: dict(passes, source, milli, why) or why only."""
    def no(why):
        return dict(passes=None, source=None, milli=None, why=why)
    if not (isinstance(price_days_, int) and not isinstance(price_days_, bool) and 0 <= price_days_ <= 14):
        return no("bad price days")
    if min_days is None:
        need = 10
    elif not (isinstance(min_days, int) and not isinstance(min_days, bool) and 1 <= min_days <= 14):
        return no("bad min price days")
    else:
        need = min_days
    if sold is None and ended is None:
        own = False
    elif not (is_copper(sold) and is_copper(ended) and sold * 1000 < MAX):
        return no("bad own data")
    else:
        own = ended >= 3
    if outside is not None and not is_copper(outside):
        return no("bad outside data")
    if own:
        milli = floor(Fraction(sold * 1000, 14))
        ok = milli >= 100
        return dict(passes=ok, source="own", milli=milli, why=None if ok else "slow seller")
    if outside is not None:
        ok = outside >= 100
        return dict(passes=ok, source="outside", milli=outside, why=None if ok else "slow seller")
    ok = price_days_ >= need
    return dict(passes=ok, source="days", milli=None, why=None if ok else "few price days")


def risk(profit, cost, deposit):
    """Profit per gold at risk in bp: (score, None) or (None, reason)."""
    if not (isinstance(profit, int) and not isinstance(profit, bool) and -MAX < profit < MAX):
        return (None, "unknown profit")
    if not is_copper(cost):
        return (None, "unknown cost")
    if not is_copper(deposit):
        return (None, "unknown deposit")
    r = cost + deposit
    if r >= MAX:
        return (None, "too large")
    if r == 0:
        return (None, "no risk")
    s = floor(Fraction(profit * 10000, r))
    if abs(s) >= MAX:
        return (None, "too large")
    return (s, None)


def deposit_burn(dep, rate_bp):
    """Expected deposit burn in copper: ceil(dep * (10000 - rate_bp) / rate_bp)."""
    if not is_copper(dep):
        return (None, "unknown deposit")
    if not (isinstance(rate_bp, int) and not isinstance(rate_bp, bool) and 1 <= rate_bp <= 10000):
        return (None, "bad sale rate")
    b = ceil(Fraction(dep * (10000 - rate_bp), rate_bp))
    if b >= MAX:
        return (None, "too large")
    return (b, None)


def observed_rate(count, total):
    if not is_copper(count) or not is_copper(total) or not 0 <= count <= total or total == 0:
        return None, "bad counts"
    return count * 10000 // total, None


def trading_hourly(net, seconds):
    if not is_int(net):
        return None, "unknown profit"
    if not is_copper(seconds) or seconds == 0:
        return None, "no active time"
    if abs(net * 3600) >= MAX:
        return None, "too large"
    return (net * 3600) // seconds, None


def posting_sale_rate(sold_posts, ended):
    """Empirical posting sell-through rate in bp: floor(sold_posts * 10000 / ended)."""
    if not (is_copper(sold_posts) and is_copper(ended) and sold_posts <= ended):
        return (None, "bad own data")
    if ended < 3:
        return (None, "few outcomes")
    return (floor(Fraction(sold_posts * 10000, ended)), None)


def ledger_roc(realized, sold_basis, deposit_burn_, hold_sec):
    """Realized ROI and conservative daily RoC from closed postings."""
    roi, why = risk(realized, sold_basis, deposit_burn_)
    if roi is None:
        return (None, None, why)
    if hold_sec is None:
        return (roi, None, None)
    if not is_copper(hold_sec):
        return (None, None, "bad hold time")
    hold_days = max(1, ceil(Fraction(max(1, hold_sec), 86400)))
    return (roi, floor(Fraction(roi, hold_days)), None)


def roc_per_day(profit, cost, dep, spd_milli, qty, historical=None):
    """Velocity-adjusted RoC per day in bp."""
    r, why = risk(profit, cost, dep)
    if r is None:
        return (None, why)
    if not is_copper(spd_milli):
        return (None, "unknown speed")
    if not (is_copper(qty) and qty >= 1):
        return (None, "bad quantity")
    turn = min(1000, spd_milli // qty)
    forecast = floor(Fraction(r * turn, 1000))
    return (min(forecast, historical) if historical is not None else forecast, None)


def regime_state(obs, today, trend):
    """Falling-market guard: 'falling' when newest 3 days in [today-13, today] are all < 80% of trend,
    OR form a 2-step slide (b <= floor(a * 9500 / 10000) and c < b and c < 80% of trend)."""
    if not is_copper(today):
        return (None, "unknown day")
    if not is_price(trend):
        return (None, "no trend")
    vals = [(d, c) for d, c in daily_values(obs) if today - 13 <= d <= today]
    if len(vals) < 3:
        return ("normal", None)
    cut = floor(Fraction(trend * 8000, 10000))
    a, b, c = vals[-3][1], vals[-2][1], vals[-1][1]
    step_cut = floor(Fraction(a * 9500, 10000))
    if (a < cut and b < cut and c < cut) or (b <= step_cut and c < b and c < cut):
        return ("falling", "falling market")
    return ("normal", None)


def should_cancel(my_unit, market_unit, trend, basis, qty, goal, vendor, bp, lost_dep, repost_dep):
    """Smart cancel decision (spec 'Smart cancel decision')."""
    def no(why):
        return dict(act=None, unit=None, total=None, net=None, depCost=None, why=why)
    if not is_price(my_unit):
        return no("unknown my price")
    if not is_price(market_unit):
        return no("no current price")
    if not (is_copper(lost_dep) and is_copper(repost_dep)):
        return no("unknown deposit")
    if market_unit >= my_unit:
        return dict(act="keep", unit=None, total=None, net=None, depCost=None, why="not undercut")
    sug = suggest(market_unit, trend, basis, qty, goal, vendor, bp)
    if sug["act"] is None:
        return no(sug["why"])
    if sug["act"] == "hold":
        return dict(act="keep", unit=None, total=None, net=None, depCost=None, why=sug["why"])
    if sug["unit"] >= my_unit:
        return dict(act="keep", unit=None, total=None, net=None, depCost=None, why="already at floor")
    dep_cost = lost_dep + repost_dep
    if dep_cost >= MAX:
        return no("too large")
    proj, pwhy = posting(sug["total"], basis, qty, bp)
    if proj is None:
        return no(pwhy)
    net = proj["profit"] - dep_cost
    if not (-MAX < net < MAX):
        return no("too large")
    if net < goal:
        return dict(act="keep", unit=sug["unit"], total=None, net=net, depCost=dep_cost, why="deposit cost too high")
    return dict(act="cancel", unit=sug["unit"], total=sug["total"], net=net, depCost=dep_cost, why=None)


def position_size(budget, buy_unit, max_share_bp=None, spd_milli=None, max_days=None, max_qty=None, outside=False):
    """Concentration- and liquidity-capped position size (spec 'Position sizing and concentration cap')."""
    if not is_copper(budget):
        return (None, None, None, "unknown budget")
    if not is_price(buy_unit):
        return (None, None, None, "unknown buy price")
    share = 2000 if max_share_bp is None else max_share_bp
    if not (isinstance(share, int) and not isinstance(share, bool) and 1 <= share <= 10000):
        return (None, None, None, "bad rate")
    days = 2 if max_days is None else max_days
    if not (isinstance(days, int) and not isinstance(days, bool) and 1 <= days <= 30):
        return (None, None, None, "bad days")
    if spd_milli is not None and not is_copper(spd_milli):
        return (None, None, None, "unknown speed")
    if max_qty is not None and not (is_copper(max_qty) and max_qty >= 1):
        return (None, None, None, "bad quantity")
    cap = floor(Fraction(budget * share, 10000))
    qty = cap // buy_unit
    by = "budget"
    if spd_milli is not None:
        if outside:
            spd_milli //= 4
        liq = (spd_milli * days) // 1000
        if spd_milli >= 100 and liq < 1:
            liq = 1
        if liq < qty:
            qty = liq
            by = "liquidity"
    if max_qty is not None and max_qty < qty:
        qty = max_qty
        by = "limit"
    return (qty, cap, by, None)


def neutral_arb(src_buy, dest_sell, qty, xfer=None):
    """Cross-faction neutral AH arbitrage (spec 'Cross-faction neutral AH arbitrage')."""
    if not is_price(src_buy):
        return (None, "unknown buy price")
    if not is_price(dest_sell):
        return (None, "unknown sale price")
    if not (is_copper(qty) and qty >= 1):
        return (None, "bad quantity")
    xu = src_buy if xfer is None else xfer
    if not is_price(xu):
        return (None, "unknown buy price")
    ncut = cut_ceil(xu, 1500)
    dcut = cut_ceil(dest_sell, 500)
    net_unit = dest_sell - dcut - ncut
    profit = (net_unit - src_buy) * qty
    basis_unit = src_buy + ncut
    if basis_unit >= MAX:
        return (None, "too large")
    basis_total = basis_unit * qty
    if not (-MAX < profit < MAX) or basis_total >= MAX:
        return (None, "too large")
    return (dict(neutralCutUnit=ncut, destCutUnit=dcut, profit=profit, basisTotal=basis_total,
                 marginBp=margin(profit, basis_total)), None)


def supply_wall(listed_qty, spd_milli=None, max_qty=None, max_days=None, req=False):
    """Supply-wall guard (spec 'Supply-wall guard')."""
    if listed_qty is None:
        if req:
            return (False, None, "unknown supply")
        return (True, None, None)
    if not (is_copper(listed_qty) and listed_qty >= 1):
        return (None, None, "bad listed qty")
    if spd_milli is not None and not is_copper(spd_milli):
        return (None, None, "unknown speed")
    mq = 10 if max_qty is None else max_qty
    if not (isinstance(mq, int) and not isinstance(mq, bool) and 1 <= mq <= 10000):
        return (None, None, "bad quantity")
    md = 5 if max_days is None else max_days
    if not (isinstance(md, int) and not isinstance(md, bool) and 1 <= md <= 30):
        return (None, None, "bad days")
    if spd_milli is not None:
        max_u = max(1, (spd_milli * md) // 1000)
        if listed_qty > max_u:
            return (False, max_u, "supply wall")
        return (True, max_u, None)
    if listed_qty >= mq:
        return (False, mq - 1, "supply wall")
    return (True, mq - 1, None)


def recent_prior_low(obs, today, lookback=None):
    """Lowest daily value in [today - lookback + 1, today - 1] (spec 'Recent prior floor')."""
    if not is_copper(today):
        return (None, "unknown day")
    lb = 7 if lookback is None else lookback
    if not (isinstance(lb, int) and not isinstance(lb, bool) and 2 <= lb <= 30):
        return (None, "bad days")
    vals = [c for d, c in daily_values(obs) if today - lb + 1 <= d < today]
    if not vals:
        return (None, None)
    return (min(vals), None)


def order_book_buy(buy_unit, trend, vwap15, depth20=None, bait=False, spd_milli=None, max_depth=None, max_days=None):
    """Order-book buy guard (spec 'Order-book buy guard')."""
    if not is_price(buy_unit):
        return (None, None, None, "unknown buy price")
    if not is_price(trend):
        return (None, None, None, "no trend")
    if not is_price(vwap15):
        return (None, None, None, "no order book")
    if depth20 is not None and not is_copper(depth20):
        return (None, None, None, "bad quantity")
    sell_cap = min(trend, vwap15)
    if depth20 is not None and depth20 > 0:
        passes, max_u, why = supply_wall(depth20, spd_milli, max_depth, max_days, False)
        if passes is None:
            return (None, None, None, why)
        if not passes:
            return (False, sell_cap, max_u, "order book wall")
    return (True, sell_cap, None, None)


def lua(v):
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int,)):
        return str(v)
    if isinstance(v, float):
        if v != v:
            return "0 / 0"
        if v in (float("inf"), float("-inf")):
            return "math.huge" if v > 0 else "-math.huge"
        return repr(v)
    if isinstance(v, str):
        return '"' + v + '"'
    if isinstance(v, dict):
        return "{ " + ", ".join(f"{k} = {lua(x)}" for k, x in v.items()) + " }"
    if isinstance(v, (list, tuple)):
        return "{ " + ", ".join(lua(x) for x in v) + " }"
    raise TypeError(v)


def build(seed=20261207, n=400):
    rnd = random.Random(seed)
    V = {"cut": [], "deposit": [], "median": [], "current": [], "trend": [], "sell": [], "flip": [], "qualify": [], "posting": [], "realized": [],
         "mul": [], "unitCeil": [], "share": [], "expected": [], "robust": [], "route": [],
         "suggest": [], "speed": [], "pricedays": [], "risk": [], "burn": [], "roc": [], "regime": [],
         "postrate": [], "ledgerroc": [], "cancel": [], "possize": [], "narb": [], "swall": [], "rlow": [], "obuy": [], "bqty": [], "rise": [], "reset": [], "qvendor": [], "novalue": [], "clearvalue": [], "prior": []}

    def book(p):
        return [p, 2, p, 2, p, 1]
    rich, cheap = book(3500), book(900)
    V["junk"] = [
        dict(days=days, vendor=vendor, bp=bp, want=junk_signal(days, vendor, bp))
        for vendor, bp, days in [
            (1000, 500, [rich] * 5), (1000, 500, [rich] * 4),
            (1000, 500, [rich] * 6 + [[]] * 4), (1000, 500, [rich] * 5 + [[]] * 4),
            (1000, 500, [[5000000, 100]] * 14), (1000, 500, [[3500, 1] * 3] * 6),
            (1000, 500, [[3500, 3, 3500, 2]] * 5),
            (1000, 500, [cheap] * 5 + [[999999, 100]]), (1000, 500, [[]] + [cheap] * 6),
            (1000, 500, [book(1579)] * 5), (1000, 500, [book(1578)] * 5),
            (1000, 1500, [book(1579)] * 5), (5000, 500, [book(6000)] * 6),
            (1000, 500, [rich]*4 + [book(4550)]), (1000, 500, [rich]*4 + [book(4551)]),
            (1000, 500, [[3500,3,3500,2,999999,99]]*7),
            (1000, 500, [book(2000)]*2 + [book(3000)]*2 + [book(9000)]*2),
            (950, 500, [book(1000)]*5),
            # A qualifying day within 7 days; the newest full day under vendor; long, malformed and absent days.
            (1000, 500, [False]*7 + [rich]*6), (1000, 500, [False]*8 + [rich]*6),
            (1000, 500, [cheap] + [rich]*8), (1000, 500, [[900, 1]] + [rich]*5),
            (1000, 500, [[3500, 1]*201]*5), (1000, 500, [[3500, 1]*2000]*5),
            (1000, 500, [[1, 0]] + [rich]*5), (1000, 500, [[3500]] + [rich]*5),
            (1000, 500, [[1, 0]]*9 + [rich]*5), (1000, 500, [rich]*5 + [[1, 0]]*9), (1000, 500, [rich]*4 + [[1, 0]]*3),
        ]
    ]

    T0 = 20000

    def add_value(sources, vendor, bp, today=T0):
        want, why = no_value(sources, today, vendor, bp)
        V["novalue"].append(dict(sources=sources, today=today, vendor=vendor, bp=bp, want=want, why=why))

    at = lambda *pairs: [[T0 - age, c] for age, c in pairs]
    add_value([at((0, 100))], 95, 500)
    add_value([at((0, 100))], 94, 500)
    add_value([at((0, 101))], 95, 500)
    add_value([at((7, 100))], 95, 500)
    add_value([at((8, 100))], 95, 500)
    add_value([at((8, 9999), (7, 100))], 95, 500)
    add_value([], 95, 500)
    add_value([[], []], 95, 500)
    add_value([at((0, 100)), False], 95, 500)
    add_value([False], 95, 500)
    add_value([at((0, 100)), at((0, 200))], 95, 500)
    add_value([at((1, 100)), at((3, 200))], 95, 500)
    add_value([at((0, 100), (1, 100), (2, 100), (3, 100), (4, 999999), (5, 100), (6, 100))], 95, 500)
    add_value([at((0, 100), (1, 200), (2, 200), (3, 200))], 95, 500)
    add_value([at((0, 100), (1, 100), (2, 200), (3, 200))], 95, 500)
    add_value([at((0, 100), (1, 200)), at((1, 100))], 95, 500)
    add_value([at((0, 100))], 95, None)
    add_value([at((0, 100))], 90, None)
    add_value([at((0, 100))], 90, 1500)
    add_value([at((0, 100))], 0, 500)
    add_value([at((0, 0))], 95, 500)
    add_value([at((0, 100))], 95, 10001)
    add_value([[[T0 + 1, 100]]], 95, 500)
    # Two price days (spec "No auction value proof").
    add_value([at((0, 100), (1, 100))], 95, 500)
    add_value([at((0, 100), (1, 100))], 94, 500)
    add_value([at((6, 100), (7, 100))], 95, 500)
    add_value([at((7, 100), (8, 100))], 95, 500)
    add_value([at((0, 100), (1, 100))], 95, None)
    add_value([at((0, 100), (1, 100))], 90, None)
    add_value([at((0, 101), (1, 101))], 95, 500)
    add_value([at((0, 200), (1, 100), (2, 100))], 95, 500)
    add_value([at((0, 100), (1, 100), (8, 9999))], 95, 500)
    add_value([at((0, 100)), at((1, 100))], 95, 500)
    add_value([at((0, 100)), at((0, 100))], 95, 500)
    add_value([at((1, 100)), at((3, 101))], 95, 500)
    add_value([at((0, 100), (1, 200), (2, 200), (3, 100))], 95, 500)
    add_value([at((1, 100), (0, 200))], 190, 500)
    for _ in range(300):
        srcs = []
        for _ in range(rnd.randint(1, 3)):
            if rnd.random() < 0.05:
                srcs.append(False)
            else:
                srcs.append([[T0 - rnd.randint(0, 10), rnd.choice([50, 100, 105, 106, 150, 1000])]
                             for _ in range(rnd.randint(0, 5))])
        add_value(srcs, rnd.choice([95, 100, 142]), rnd.choice([500, 1500, None]))

    def add_clear(sources, vendor, bp, min_profit=500, margin_pct=20):
        want, why = clear_value(sources, T0, vendor, bp, min_profit, margin_pct)
        V["clearvalue"].append(dict(sources=sources, today=T0, vendor=vendor, bp=bp, minProfit=min_profit,
                                    marginPct=margin_pct, want=want, why=why))

    add_clear([at((0, 200000))], 25, 500)
    add_clear([at((0, 43))], 22, 500)
    add_clear([at((0, 200000)), at((0, 26))], 25, 500)          # one source disagrees
    add_clear([at((0, 200000)), at((3, 26))], 25, 500)          # its newest quote counts, however old
    add_clear([at((0, 200000), (1, 26), (2, 26))], 25, 500)     # median under
    add_clear([at((0, 26), (1, 200000), (2, 200000))], 25, 500) # newest under
    add_clear([at((0, 200000), (1, 26))], 25, 500)              # even median
    add_clear([at((0, 619))], 25, 500)                          # 589 - 25 >= 500
    add_clear([at((0, 619))], 25, None)                         # unknown house: neutral cut
    add_clear([at((0, 553))], 25, 500)                          # gain 500 exactly
    add_clear([at((0, 552))], 25, 500)                          # gain 499
    add_clear([at((0, 11579))], 10000, 500)                     # margin 10%
    add_clear([at((0, 12632))], 10000, 500)                     # margin 20.0%
    add_clear([at((0, 12631))], 10000, 500)
    add_clear([at((7, 200000))], 25, 500)
    add_clear([at((8, 200000))], 25, 500)
    add_clear([at((0, 200000)), False], 25, 500)
    add_clear([], 25, 500)
    add_clear([at((0, 200000))], 0, 500)
    add_clear([at((0, 200000))], 25, 10001)
    add_clear([at((0, 200000))], 25, 500, 0)
    add_clear([at((0, 200000))], 25, 500, 500, 1001)
    for _ in range(n):
        srcs = []
        for _ in range(rnd.randint(1, 3)):
            if rnd.random() < 0.05:
                srcs.append(False)
            else:
                srcs.append([[T0 - d, rnd.choice([50, 600, 700, 1000, 5000, 200000])]
                             for d in rnd.sample(range(0, 11), rnd.randint(0, 5))])
        add_clear(srcs, rnd.choice([25, 100, 500]), rnd.choice([500, 1500, None]), rnd.choice([1, 500]),
                  rnd.choice([0, 20, 300]))

    for spd, listed in [(None, 1), (99, 1), (100, None), (1000, None), (1000, 1), (1000, 0), (100, 10), (5000, 1),
                        (2000, 10), (20000, None), (1000, 20), (1000, 21)]:
        V["prior"].append(dict(speed=spd, listed=listed, want=prior_sale_rate(spd, listed)))

    V["vendorDelta"] = [
        dict(received=received, count=count, ask=ask, bp=bp,
             want=None if ask is None else received - count * floor(Fraction(ask * (10000-bp),10000)))
        for received,count,ask,bp in [(200,2,100,500),(100,3,101,500),(10,1,None,1500),(85,1,100,1500)]
    ]

    V["vendorQty"] = [
        dict(tier=tier, lots=lots, affordable=gold, want=vendor_qty(tier, lots, gold))
        for tier, lots in [(None, None), (80, None), (4, None), (20, [1]*20),
                           (20, [20]), (39, [7, 20, 12]), (24, [12, 12]), (21, [21])]
        for gold in [0, 1, 10, 19, 20, 100]
    ]

    # Spec scenarios first.
    V["cut"] += [dict(sale=16000, bp=500, want=800), dict(sale=19, bp=500, want=1), dict(sale=0, bp=1500, want=0),
                 dict(sale=1, bp=1, want=1), dict(sale=10000, bp=10000, want=10000), dict(sale=MAX - 1, bp=500, want=cut_ceil(MAX - 1, 500))]
    V["deposit"] += [dict(vendor=461, qty=1, hours=8, house="faction", min=0, want=93),
                     dict(vendor=20, qty=1, hours=2, house="faction", min=100, want=100),
                     dict(vendor=461, qty=20, hours=24, house="neutral", min=0, want=deposit(461, 20, 24, "neutral", 0)),
                     dict(vendor=0, qty=5, hours=24, house="faction", min=0, want=0),
                     dict(vendor=7, qty=3, hours=2, house="mystery", min=0, want=deposit(7, 3, 2, "mystery", 0))]
    V["median"] += [dict(values=[100, 101, 300, 9000], want=200), dict(values=[5], want=5), dict(values=[3, 4], want=3),
                    dict(values=[MAX - 1, MAX - 3], want=MAX - 2)]
    V["current"] += [dict(obs=[[100, 500]], today=103, max=1, want=None, why="stale"),
                     dict(obs=[[100, 500], [101, 400]], today=101, max=1, want=400, why=0),
                     dict(obs=[[101, 400], [101, 450]], today=102, max=1, want=450, why=1),
                     dict(obs=[[105, 400]], today=101, max=1, want=None, why="no data"),
                     dict(obs=[[101, 0]], today=101, max=1, want=None, why="no data")]
    V["sell"] += [dict(expected=16000, basis=15500, source="vendor", qty=1, bp=500, want=sell(16000, 15500, "vendor", 1, 500))]
    V["qualify"] += [dict(profit=3000, basis=10000, minProfit=0, minBp=3000, want=True),
                     dict(profit=2999, basis=10000, minProfit=0, minBp=3000, want=False),
                     dict(profit=10000, basis=0, minProfit=10000, minBp=3000, want=True),
                     dict(profit=9999, basis=0, minProfit=10000, minBp=3000, want=False),
                     dict(profit=-5, basis=100, minProfit=0, minBp=0, want=False)]

    def add_posting(bo, b, q, bp):
        w, why = posting(bo, b, q, bp)
        V["posting"].append(dict(buyout=bo, basis=b, qty=q, bp=bp, want=w, why=why))

    def add_realized(bid, cons, b, q):
        w, why = realized(bid, cons, b, q)
        V["realized"].append(dict(bid=bid, consignment=cons, basis=b, qty=q, want=w, why=why))

    # Spec scenarios and boundaries: checked basis totals and the signed profit range.
    for args in [(10001, 5, 20, 500), (1, 2 ** 52, 4, 500), (1, 2 ** 52, 4, 0), (MAX - 1, 2 ** 52, 2, 0),
                 (MAX - 1, 2 ** 52 - 1, 2, 0), (1, MAX - 1, 1, 0), (MAX - 1, MAX - 1, 1, 0), (MAX - 1, 0, 1, 1500)]:
        add_posting(*args)
    for args in [(16000, 800, 155, 1), (0, 0, 2 ** 52, 4), (MAX - 1, 0, 2 ** 52, 2), (MAX - 1, 0, 2 ** 52 - 1, 2),
                 (0, 0, MAX - 1, 1), (MAX - 1, MAX - 1, MAX - 1, 1), (100, 200, 0, 1), (100, 0, None, 1),
                 (100, 0, 5, 0), (None, 0, 5, 1), (MAX, 0, 5, 1)]:
        add_realized(*args)
    # Margin boundaries: the answer fits although profit × 10000 does not; |margin| at and below 2^53.
    for e, b, q, bp in [(2 * 10 ** 12, 10 ** 12, 1, 0), (2 ** 52 + 5000, 5000, 1, 0), (2 ** 52 + 4999, 5000, 1, 0),
                        (2 ** 52 + 1, 1, 1, 0), (1, 2 ** 52 + 1, 1, 0), (MAX - 1, MAX - 2, 1, 0),
                        (MAX - 1, 3, 1, 500), (10 ** 6, 3, 2 ** 20, 1500)]:
        V["sell"].append(dict(expected=e, basis=b, source="purchase", qty=q, bp=bp, want=sell(e, b, "purchase", q, bp)))
    for buy, su, q, bp in [(10 ** 12, 2 * 10 ** 12, 1, 0), (5000, 2 ** 52 + 5000, 1, 0), (1, 2 ** 52 + 1, 1, 0),
                           (MAX - 2, MAX - 1, 1, 0)]:
        V["flip"].append(dict(buy=buy, sell=su, qty=q, bp=bp, want=flip(buy, su, q, bp)))
    # Qualification boundaries with intermediates beyond 2^53.
    b9 = MAX - 1
    edge = -(-b9 * 3000 // 10000)
    for p_, b_, mp_, mb_ in [(10 ** 12, 10 ** 12, 0, 3000), (b9, b9, 0, 10000), (b9, b9, 0, 10001), (b9 - 1, b9, 0, 10000),
                             (edge, b9, 0, 3000), (edge - 1, b9, 0, 3000), (b9, 1, 0, 100000), (1, b9, 0, 1),
                             (1, b9, 0, 0), (b9, b9 // 10, 0, 100000), (b9, b9 // 10 + 1, 0, 100000),
                             (b9, 2 ** 40, 10 ** 15, 3000), (10 ** 15 - 1, 2 ** 40, 10 ** 15, 0)]:
        V["qualify"].append(dict(profit=p_, basis=b_, minProfit=mp_, minBp=mb_, want=qualifies(p_, b_, mp_, mb_)))

    def add_mul(u, q):
        w, why = mul(u, q)
        V["mul"].append(dict(unit=u, qty=q, want=w, why=why))

    def add_uc(t, q):
        w, why = unit_ceil(t, q)
        V["unitCeil"].append(dict(total=t, qty=q, want=w, why=why))

    def add_share(c, b):
        w, why = share(c, b)
        V["share"].append(dict(copper=c, bp=b, want=w, why=why))

    def add_exp(c, t, cd, pd):
        w, a, b = expected(c, t, cd, pd)
        V["expected"].append(dict(current=c, trend=t, currentDay=cd, purchaseDay=pd, want=w,
                                  why=a, ignored=b))

    # Spec scenarios and edges: helpers.
    for u, q in [(10000, 5), (0, 5), (7, 0), (2 ** 52, 2), (2 ** 52 - 1, 2), (MAX - 1, 1), (1, MAX - 1),
                 (None, 3), (3, None), (-1, 3), (3, -1), (1.5, 2), (2, 1.5), (MAX, 1)]:
        add_mul(u, q)
    for t, q in [(10, 3), (9, 3), (0, 3), (1, 3), (MAX - 1, 2), (10, 0), (10, -1), (None, 3), (10, None),
                 (-10, 3), (1.5, 1), (10, 1.5)]:
        add_uc(t, q)
    for c, b in [(1000000, 1000), (999, 1000), (1000000, 0), (1000000, 20000), (1000000, 10000), (1000000, 10001),
                 (1000000, -5), (MAX - 1, 9999), (MAX - 1, 10000), (None, 1000), (-1, 1000), (1000, None), (1000, 1.5),
                 (1.5, 1000), (9999, 1), (100, MAX), (100, -MAX), (100, 2 ** 60), (100, -(2 ** 60)), (MAX - 1, MAX),
                 (100, MAX - 1), (100, float("inf")), (100, float("-inf")), (100, float("nan"))]:
        add_share(c, b)
    # Spec scenarios and edges: expected price, with and without a purchase.
    for args in [(500, 400, None, None), (500, None, None, None), (None, 400, None, None), (0, 400, None, None),
                 (500, 0, None, None), (300, 1000, 100, 100), (300, None, 100, 100), (300, 1000, 101, 100),
                 (300, None, 101, 100), (300, 1000, 99, 100), (1000, 300, 100, 100), (300, 1000, None, 100),
                 (300, 1000, 100, -1), (300, 1000, 100, 1.5), (300, 1000, 100, None)]:
        add_exp(*args)
    for _ in range(n):
        sale = rnd.choice([rnd.randint(0, 99), rnd.randint(0, 10 ** 6), rnd.randint(0, 2 * 10 ** 9)])
        bp = rnd.choice([500, 1500, rnd.randint(0, 10000)])
        V["cut"].append(dict(sale=sale, bp=bp, want=cut_ceil(sale, bp)))

        vend, qty = rnd.randint(0, 200000), rnd.randint(1, 200)
        hours, house = rnd.choice([2, 8, 24]), rnd.choice(["faction", "neutral", "unknown"])
        mn = rnd.choice([0, 1, 100])
        V["deposit"].append(dict(vendor=vend, qty=qty, hours=hours, house=house, min=mn, want=deposit(vend, qty, hours, house, mn)))

        vals = [rnd.randint(1, 10 ** rnd.randint(1, 8)) for _ in range(rnd.randint(1, 15))]
        V["median"].append(dict(values=vals, want=median(vals)))

        today = rnd.randint(20000, 21000)
        obs = [[today - rnd.randint(-2, 25), rnd.choice([0, rnd.randint(1, 10 ** 6)])] for _ in range(rnd.randint(0, 20))]
        mx = rnd.choice([0, 1, 3])
        c, w = current(obs, today, mx)
        V["current"].append(dict(obs=obs, today=today, max=mx, want=c, why=w))
        win, mp = rnd.choice([7, 14, 30]), rnd.choice([1, 3, 5])
        t, tw = trend(obs, today, win, mp)
        V["trend"].append(dict(obs=obs, today=today, window=win, min=mp, want=t, why=tw))

        exp_, basis = rnd.randint(1, 10 ** 7), rnd.choice([0, rnd.randint(0, 10 ** 7)])
        src, q, cbp = rnd.choice(["vendor", "purchase"]), rnd.randint(1, 200), rnd.choice([500, 1500])
        if src == "purchase" and basis == 0:
            basis = 1
        V["sell"].append(dict(expected=exp_, basis=basis, source=src, qty=q, bp=cbp, want=sell(exp_, basis, src, q, cbp)))

        buy, su = rnd.randint(1, 10 ** 7), rnd.randint(1, 10 ** 7)
        V["flip"].append(dict(buy=buy, sell=su, qty=q, bp=cbp, want=flip(buy, su, q, cbp)))

        bo, pb, pq = rnd.randint(1, 10 ** 8), rnd.randint(0, 10 ** 6), rnd.randint(1, 200)
        add_posting(bo, pb, pq, cbp)
        add_realized(bo, rnd.randint(0, bo), pb, pq)
        # Large amounts: products beyond 2^53 and margins that may leave the range.
        add_posting(rnd.randint(1, MAX - 1), rnd.randint(0, 2 ** rnd.randint(30, 52)), rnd.randint(1, 2 ** 12), cbp)
        bid = rnd.randint(0, MAX - 1)
        add_realized(bid, rnd.randint(0, bid), rnd.randint(0, 2 ** rnd.randint(30, 52)), rnd.randint(1, 2 ** 12))
        e2, b2_, q2 = rnd.randint(1, 2 ** 40), rnd.randint(0, 2 ** rnd.randint(0, 40)), rnd.randint(1, 1000)
        V["sell"].append(dict(expected=e2, basis=b2_, source="purchase", qty=q2, bp=cbp, want=sell(e2, b2_, "purchase", q2, cbp)))
        V["flip"].append(dict(buy=b2_ + 1, sell=e2, qty=q2, bp=cbp, want=flip(b2_ + 1, e2, q2, cbp)))
        pq_, bq_, mb3 = rnd.randint(0, MAX - 1), rnd.randint(1, MAX - 1), rnd.choice([3000, rnd.randint(0, 100000)])
        V["qualify"].append(dict(profit=pq_, basis=bq_, minProfit=0, minBp=mb3, want=qualifies(pq_, bq_, 0, mb3)))

        p, b = rnd.randint(-10 ** 7, 10 ** 7), rnd.choice([0, rnd.randint(1, 10 ** 7)])
        mp_, mb = rnd.choice([0, 10000, rnd.randint(0, 10 ** 6)]), rnd.choice([3000, rnd.randint(0, 100000)])
        V["qualify"].append(dict(profit=p, basis=b, minProfit=mp_, minBp=mb, want=qualifies(p, b, mp_, mb)))

        add_mul(rnd.choice([0, rnd.randint(1, 10 ** 6), rnd.randint(1, 2 ** 40)]),
                rnd.choice([0, rnd.randint(1, 200), rnd.randint(1, 2 ** 20)]))
        add_uc(rnd.choice([0, rnd.randint(1, 10 ** 9)]), rnd.choice([0, rnd.randint(1, 200)]))
        add_share(rnd.choice([0, rnd.randint(1, 10 ** 9), rnd.randint(1, MAX - 1)]),
                  rnd.choice([0, 1000, rnd.randint(-100, 12000), rnd.randint(-2 ** 60, 2 ** 60)]))
        cd = rnd.randint(20000, 20010)
        add_exp(rnd.choice([None, rnd.randint(1, 10 ** 6)]), rnd.choice([None, rnd.randint(1, 10 ** 6)]), cd,
                rnd.choice([None, cd - rnd.randint(-2, 2)]))
        # Boundary: exactly at the margin.
        b2 = rnd.randint(1, 10 ** 6) * 10000
        for pp in (b2 * mb // 10000, b2 * mb // 10000 - 1):
            V["qualify"].append(dict(profit=pp, basis=b2, minProfit=0, minBp=mb, want=qualifies(pp, b2, 0, mb)))
    # Robust trend and buy route (spec: Robust trend price, Buy rule).
    T = 20000

    def add_robust(obs, window=14, min_days=5, today=T):
        r = robust(obs, today, window, min_days)
        V["robust"].append(dict(obs=obs, today=today, window=window, min=min_days, **r))

    add_robust([[T - i, 1000] for i in range(1, 14)] + [[T, 8000]])  # one 8x spike
    add_robust([[T - i, 8000] for i in range(8)] + [[T - i, 1000] for i in range(8, 14)])  # sustained rise
    add_robust([[T - i, 1000] for i in range(3)])  # three days only
    add_robust([[T - i, 1000] for i in range(1, 14)] + [[T, 1150]])  # on the border
    add_robust([[T - i, 1000] for i in range(1, 14)] + [[T, 1151]])  # just outside
    add_robust([[T, 1000], [T, 1200], [T, 9000]] + [[T - i, 1200] for i in range(1, 6)])  # median of a day's scans
    add_robust([[T - i, 1000] for i in range(5)])
    add_robust([[T - i, 1000] for i in range(4)])
    add_robust([])
    add_robust([[T - 14, 1000]] + [[T - i, 1000] for i in range(5)])  # a day outside the window
    add_robust([[T + 1, 1000]] + [[T - i, 1000] for i in range(5)])  # a day in the future
    add_robust([[T - i, 90 * 10 ** 9] for i in range(6)])
    add_robust([[T - i, 90 * 10 ** 9 - 1] for i in range(6)])
    add_robust([[T - i, 1000] for i in range(5)], window=0)
    add_robust([[T - i, 1000] for i in range(5)], today=None)
    add_robust([[T - i, c] for i, c in enumerate([100] * 13 + [5000])], min_days=13)
    add_robust([[T - i, c] for i, c in enumerate([100] * 13 + [5000])], min_days=14)
    add_robust([[T - i, c] for i, c in enumerate([1001, 1000, 1001, 1000, 1001, 1000])], min_days=1)  # even count
    add_robust([[T - i, c] for i, c in enumerate([1, 2, 3, 4])], min_days=1)

    def add_route(buy, age, trend, sp, vendor, bp):
        r, a, b = buy_route(buy, age, trend, sp, vendor, bp)
        V["route"].append(dict(buy=buy, age=age, trend=trend, spread=sp, vendor=vendor, bp=bp, want=r, a=a, b=b))

    for args in [(7000, 0, 10000, 500, None, 500), (7001, 0, 10000, 500, None, 500), (1000, 0, 10000, 3500, None, 500),
                 (1000, 0, 10000, 3501, None, 500), (1000, 1, 10000, 500, None, 500), (500, 0, None, None, 800, 500),
                 (500, 0, None, None, 500, 500), (500, 0, None, None, 499, 500), (500, 0, 10000, 9000, 800, 500),
                 (1000, 0, 10000, 500, 9500, 500), (1000, 0, 10000, 500, 9499, 500), (1000, 0, 10000, 500, 9501, 500),
                 (0, 0, 10000, 500, None, 500), (1000, 0, 10000, 500, None, 20000), (1000, 0, 10000, None, None, 500),
                 (1000, 0, 0, 500, None, 500), (1000, 0, None, 500, None, 500), (1000, 0, 10000, 500, 0, 500),
                 (1000, 0, 10000, 500, None, 1500), (1000, 0, 10000, 3501, 1001, 500), (1000, 0, 10000, 500, 1001, 20000)]:
        add_route(*args)

    for _ in range(n):
        # A calm base with spikes and dips, repeated scans, and days outside the window.
        base = rnd.choice([rnd.randint(1, 50), rnd.randint(100, 10 ** 5), rnd.randint(10 ** 5, 10 ** 9)])
        days = rnd.sample(range(T - 18, T + 2), rnd.randint(0, 20))
        obs = []
        noise = rnd.choice([0, 0, 3, 10, 40])
        for d in days:
            v = base + (rnd.randint(-noise, noise) * base // 100 if noise else 0)
            if rnd.random() < 0.2:
                v = base * rnd.choice([2, 5, 8]) if rnd.random() < 0.6 else max(1, base // rnd.choice([3, 8]))
            obs.append([d, max(1, v)])
            if rnd.random() < 0.2:
                obs.append([d, max(1, v + rnd.randint(-(base // 3), base))])
        rnd.shuffle(obs)
        add_robust(obs, rnd.choice([14, 14, 7, 30, 3]), rnd.choice([1, 3, 5, 5, 7]))
        tr = rnd.choice([None, rnd.randint(1, 10 ** 7), 10 ** rnd.randint(1, 9)])
        sp = rnd.choice([None, rnd.randint(0, 5000), 3500, 3501])
        bu = rnd.choice([rnd.randint(1, 10 ** 7), (tr or 1000) * 7 // 10, (tr or 1000) * 7 // 10 + 1])
        add_route(max(bu, 1), rnd.choice([0, 0, 0, 1]), tr, sp, rnd.choice([None, 0, rnd.randint(1, 10 ** 7), bu, bu + 1]),
                  rnd.choice([500, 1500]))

    # Suggested price, sale speed, price days and profit per gold at risk (spec: Suggested price, Sale speed gate,
    # Profit per gold at risk).
    def add_suggest(cur, trend, basis, qty, goal, vendor, bp):
        r = suggest(cur, trend, basis, qty, goal, vendor, bp)
        V["suggest"].append(dict(current=cur, trend=trend, basis=basis, qty=qty, goal=goal, vendor=vendor, bp=bp, **r))

    for args in [(1000, 1100, 300, 1, 100, None, 500), (2000, 1100, 300, 1, 100, None, 500), (849, 1000, 300, 1, 100, None, 500),
                 (850, 1000, 300, 1, 100, None, 500), (400, 450, 300, 1, 100, None, 500), (400, 421, 300, 1, 100, None, 500),
                 (400, 422, 300, 1, 100, None, 500), (400, 450, 300, 1, 100, 430, 500), (400, 450, 300, 1, 100, 451, 500),
                 (1000, 1100, 0, 1, 0, None, 500), (1, 1, 0, 1, 0, None, 500), (2, 2, 0, 1, 0, None, 500),
                 (1000, 1100, 300, 20, 100, None, 500), (1000, 1100, 300, 20, 101, None, 500), (1000, 1100, 300, 3, 100, None, 1500),
                 (1000, 1100, 300, 1, 100, None, 0), (1000, 1100, 300, 1, 100, None, 9999), (1000, 1100, 300, 1, 100, None, 10000),
                 (1000, 1100, 300, 1, 100, None, None), (None, 1100, 300, 1, 100, None, 500), (0, 1100, 300, 1, 100, None, 500),
                 (1000, None, 300, 1, 100, None, 500), (1000, 0, 300, 1, 100, None, 500), (1000, 1100, None, 1, 100, None, 500),
                 (1000, 1100, 300, 1, None, None, 500), (1000, 1100, 300, 0, 100, None, 500), (1000, 1100, 300, None, 100, None, 500),
                 (1000, 1100, 300, 1, 100, 0, 500), (1000, 1100, 300, 1, 100, "x", 500), (10 ** 15, 10 ** 15, 300, 1, 100, None, 500),
                 (10 ** 15, 10 ** 14, 300, 1, 100, None, 500), (1000, 1100, 10 ** 12, 1, 100, None, 500),
                 (1000, 1100, 10 ** 12, 1, 100, None, 500), (2 ** 40, 2 ** 40, 300, 2 ** 20, 100, None, 500),
                 (2 ** 52, 2 ** 52, 300, 2, 100, None, 500), (MAX - 1, MAX - 1, 300, 1, 100, None, 500), (10 ** 12, 10 ** 12, 0, 1, 0, None, 500)]:
        add_suggest(*args)

    def add_speed(pd_, sold, ended, min_days=None, outside=None):
        V["speed"].append(dict(priceDays=pd_, sold=sold, ended=ended, minDays=min_days, outside=outside,
                               **speed(pd_, sold, ended, min_days, outside)))

    for args in [(10, None, None), (9, None, None), (14, None, None), (0, None, None), (15, None, None), (-1, None, None), (10.5, None, None),
                 (None, None, None), (5, 2, 3), (5, 1, 3), (14, 1, 3), (5, 0, 3), (5, 1, 2), (5, 5, 2), (5, 2, 14), (5, 14, 20), (5, 3, 3),
                 (10, 1, None), (10, None, 3), (10, -1, 3), (10, 1.5, 3), (10, 1, "x"), (10, 2 ** 52, 3), (0, 2, 3), (9, 0, 0), (10, 0, 0),
                 (3, None, None, 3), (2, None, None, 3), (5, None, None, 5), (4, None, None, 5), (7, None, None, 7), (6, None, None, 7),
                 (1, None, None, 1), (14, None, None, 14), (3, None, None, 0), (3, None, None, 15), (3, None, None, 1.5), (3, None, None, "x"),
                 (3, None, None, None, 100), (3, None, None, None, 99), (14, None, None, None, 0), (0, None, None, None, 500),
                 (5, 2, 3, None, 0), (5, 1, 3, None, 500), (5, 1, 2, None, 150), (5, None, None, None, -1),
                 (5, None, None, None, 1.5), (5, None, None, None, "x"), (5, None, None, None, MAX)]:
        add_speed(*args)

    def add_pricedays(obs, today=T):
        w, why = price_days(obs, today)
        V["pricedays"].append(dict(obs=obs, today=today, want=w, why=why))

    add_pricedays([[T - i, 1000] for i in range(14)])
    add_pricedays([[T - i, 1000] for i in range(15)])
    add_pricedays([[T - i, 1000] for i in range(10)] + [[T - i, 0] for i in range(10, 14)])
    add_pricedays([[T, 1000], [T, 1200], [T - 13, 5], [T - 14, 5], [T + 1, 5]])
    add_pricedays([])
    add_pricedays([[T, 1000]], today=None)

    def add_risk(profit, cost, deposit):
        w, why = risk(profit, cost, deposit)
        V["risk"].append(dict(profit=profit, cost=cost, deposit=deposit, want=w, why=why))

    for args in [(3000, 10000, 500), (3000, 10000, 0), (3000, 10000, None), (3000, 0, 0), (0, 0, 0), (0, 10000, 500), (-500, 10000, 500),
                 (-1, 3, 0), (1, 3, 0), (3000, 0, 100), (3000, 10 ** 9, "x"), (None, 100, 100), (3000, None, 100), (3000, 100, -1),
                 (MAX - 1, 1, 0), (MAX - 1, MAX - 1, 1), (MAX - 1, MAX - 1, 0), (MAX - 1, 2 ** 52, 2 ** 52), (10 ** 6, 3, 2 ** 20),
                 (1.5, 100, 100), (-(MAX - 1), 1, 0), (-(MAX - 1), 10 ** 12, 10 ** 12)]:
        add_risk(*args)

    def add_burn(dep, rate):
        w, why = deposit_burn(dep, rate)
        V["burn"].append(dict(deposit=dep, rate=rate, want=w, why=why))

    for args in [(100, 5000), (100, 1000), (100, 3333), (100, 10000), (0, 5000), (100, 1), (100, 0), (100, 10001),
                 (-1, 5000), (None, 5000), (100, None), (100, 1.5), (MAX - 1, 5000), (MAX - 1, 10000), (2 ** 50, 1),
                 (1801800210991, 2)]:
        add_burn(*args)

    V["observed"] = []
    for count, total in [(0, 0), (None, 1), (1, None), (1, 3), (2, 3), (0, 1), (1, 1), (5, 4), (MAX-2, MAX-1)]:
        w, why = observed_rate(count, total)
        V["observed"].append(dict(count=count, total=total, want=w, why=why))

    V["hourly"] = []
    for net, seconds in [(None, 3), (3, None), (2, 0), (2, -5), (0, 1), (1, 7), (10, 3600),
                         (-1, 7200), (-42, 11), (MAX // 3600 + 1, 7200), (-(MAX // 3600 + 1), 7200)]:
        w, why = trading_hourly(net, seconds)
        V["hourly"].append(dict(net=net, seconds=seconds, want=w, why=why))

    def add_postrate(sp, en):
        w, why = posting_sale_rate(sp, en)
        V["postrate"].append(dict(soldPosts=sp, ended=en, want=w, why=why))

    for args in [(1, 10), (0, 3), (3, 3), (2, 3), (1, 3), (2, 2), (0, 0), (4, 3), (-1, 5), (None, 5), (1, None),
                 (MAX - 1, MAX - 1), (1, MAX - 1), (2 ** 50, 2 ** 51)]:
        add_postrate(*args)

    def add_ledgerroc(real, basis, burn_, hold):
        roi, roc_, why = ledger_roc(real, basis, burn_, hold)
        V["ledgerroc"].append(dict(realized=real, soldBasis=basis, depositBurn=burn_, holdSec=hold, roi=roi, roc=roc_, why=why))

    for args in [(850, 1000, 50, 172800), (900, 1000, 0, 14400), (900, 1000, 0, 0), (900, 1000, 0, 86401),
                 (900, 1000, 0, None), (-100, 1000, 50, 172800), (-1, 1000, 0, 172800),
                 (900, 1000, 0, -1), (900, 1000, 0, 1.5), (900, 0, 0, 86400), (None, 1000, 0, 86400)]:
        add_ledgerroc(*args)

    def add_cancel(my, mkt, tr, basis, qty, goal, vendor, bp, ld, rd):
        r = should_cancel(my, mkt, tr, basis, qty, goal, vendor, bp, ld, rd)
        V["cancel"].append(dict(my=my, mkt=mkt, trend=tr, basis=basis, qty=qty, goal=goal, vendor=vendor, bp=bp,
                                lostDep=ld, repostDep=rd, **r))

    for args in [(1000, 950, 1000, 300, 1, 100, None, 500, 50, 50),
                 (950, 950, 1000, 300, 1, 100, None, 500, 50, 50),
                 (900, 950, 1000, 300, 1, 100, None, 500, 50, 50),
                 (1000, 950, 1000, 300, 1, 550, None, 500, 50, 50),
                 (1000, 950, 1000, 300, 1, 501, None, 500, 50, 50),
                 (1000, 950, 1000, 300, 1, 502, None, 500, 50, 50),
                 (1000, 800, 1000, 300, 1, 100, None, 500, 50, 50),
                 (422, 410, 450, 300, 1, 100, None, 500, 10, 10),
                 (0, 950, 1000, 300, 1, 100, None, 500, 50, 50),
                 (1000, 0, 1000, 300, 1, 100, None, 500, 50, 50),
                 (1000, 950, 1000, 300, 1, 100, None, 500, None, 50),
                 (1000, 950, 1000, 300, 1, 100, None, 500, 50, None),
                 (1000, 950, 1000, 300, 1, 100, None, 500, 2 ** 52, 2 ** 52)]:
        add_cancel(*args)

    V["flip"].append(dict(buy=70000, sell=100000, qty=1, bp=500, burn=2000,
                          want=flip(70000, 100000, 1, 500, 2000)))

    def add_possize(b, bu, sh=None, spd=None, days=None, mq=None, outside=None):
        q, cap, by, why = position_size(b, bu, sh, spd, days, mq, outside)
        V["possize"].append(dict(budget=b, buyUnit=bu, share=sh, speed=spd, days=days, maxQty=mq, **({"outside": True} if outside else {}),
                                 qty=q, cap=cap, by=by, why=why))

    for outside_speed in (399, 400, 10000, 11999):
        add_possize(100000, 1000, spd=outside_speed, outside=True)
    for args in [(100000, 5000, 2000, None, None, None), (100000, 1000, 2000, 1500, 2, None),
                 (100000, 1000, 2000, 100, 2, None), (100000, 1000, 2000, 99, 2, None),
                 (100000, 1000, 2000, 5000, 2, 5), (100000, 1000, None, None, None, None),
                 (None, 1000), (100000, 0), (100000, 1000, 0), (100000, 1000, 10001),
                 (100000, 1000, 2000, -1), (100000, 1000, 2000, 500, 0), (100000, 1000, 2000, 500, 31),
                 (100000, 1000, 2000, 500, 2, 0), (MAX - 1, 1000, 2000, MAX - 1, 2, None)]:
        add_possize(*args)

    def add_narb(sb, ds, q, x=None):
        w, why = neutral_arb(sb, ds, q, x)
        V["narb"].append(dict(src=sb, dest=ds, qty=q, xfer=x, want=w, why=why))

    for args in [(10000, 20000, 1), (10000, 20000, 5), (10000, 12000, 1), (10000, 20000, 1, 1),
                 (0, 20000, 1), (10000, 0, 1), (10000, 20000, 0), (10000, 20000, 1, 0),
                 (MAX - 1, 20000, 1), (2 ** 50, 2 ** 51, 10)]:
        add_narb(*args)

    def add_swall(lq, spd=None, mq=None, md=None, req=False):
        p, mu, why = supply_wall(lq, spd, mq, md, req)
        V["swall"].append(dict(listedQty=lq, speed=spd, maxQty=mq, maxDays=md, req=req, passes=p, maxUnits=mu, why=why))

    for args in [(None,), (None, None, None, None, True), (1,), (9,), (10,), (16,), (16, 10000), (50, 10000), (51, 10000), (1, 0), (2, 0),
                 (0,), (-1,), (5, -1), (5, None, 0), (5, None, 10001), (5, 500, None, 0), (5, 500, None, 31),
                 (100, MAX - 1, None, 5)]:
        add_swall(*args)

    def add_rlow(obs_, today=T, lb=None):
        w, why = recent_prior_low(obs_, today, lb)
        V["rlow"].append(dict(obs=obs_, today=today, lb=lb, want=w, why=why))

    add_rlow([[T - 5, 2000], [T - 4, 2000], [T - 3, 8050], [T - 2, 6900], [T - 1, 6049], [T, 2848]])
    add_rlow([[T - 7, 1000], [T - 6, 5000], [T, 500]])
    add_rlow([[T, 500]])
    add_rlow([[T - 1, 500]], None, 7)
    add_rlow([[T - 1, 500]], T, 1)
    add_rlow([[T - 1, 500]], T, 31)

    def add_obuy(bu, tr, v15, d20=None, bait=False, spd=None, md=None, mdays=None):
        p, cap, mu, why = order_book_buy(bu, tr, v15, d20, bait, spd, md, mdays)
        V["obuy"].append(dict(buyUnit=bu, trend=tr, vwap15=v15, depth20=d20, bait=bait, speed=spd,
                              maxDepth=md, maxDays=mdays, passes=p, sellCap=cap, maxUnits=mu, why=why))

    for args in [
        (3000, 10000, 6000, 3, False),
        (3000, 10000, 12000, 3, False),
        (3000, 10000, 6000, 25, False),
        (3000, 10000, 6000, 25, False, 10000),
        (1000, 10000, 9500, 50, True),
        (3000, 10000, 6000, 0, False),
        (3000, 10000, 6000, None, False),
        (0, 10000, 6000),
        (3000, 0, 6000),
        (3000, 10000, 0),
        (3000, 10000, 6000, -1, False),
        (3000, 10000, 6000, 5, False, -1),
    ]:
        add_obuy(*args)

    # New BuyRoute vectors: margin-driven cap for >=1/day & liquid volatile exception (35-50%, >=5/day, >=7 days).
    for args in [
        (8260, 0, 10000, 500, None, 500, 1000, 2000, 10, 9500),
        (8261, 0, 10000, 500, None, 500, 1000, 2000, 10, 9500),
        (7391, 0, 10000, 500, None, 1500, 1000, 2000, 10, 9500),
        (7392, 0, 10000, 500, None, 1500, 1000, 2000, 10, 9500),
        (7001, 0, 10000, 500, None, 500, 1000, 999, 10, 9500),
        (6000, 0, 10000, 4500, None, 500, 1000, 6000, 8, 7500),
        (6000, 0, 10000, 5000, None, 500, 1000, 5000, 7, 7500),
        (6000, 0, 10000, 5001, None, 500, 1000, 6000, 8, 7500),
        (6000, 0, 10000, 4500, None, 500, 1000, 4999, 8, 7500),
        (6000, 0, 10000, 4500, None, 500, 1000, 6000, 6, 7500),
        (6196, 0, 10000, 4500, None, 500, 1000, 6000, 8, 7500),
        (6000, 0, 7000, 4500, None, 500, 1000, 6000, 8, 7500),  # p25 > trend: trend wins
        (8000, 0, 10000, 500, None, 500, 200000, 2000, 10, 9500),  # minMarginBp > 100000 falls back to 70%
    ]:
        r_, a_, b_ = buy_route(*args)
        V["route"].append(dict(buy=args[0], age=args[1], trend=args[2], spread=args[3], vendor=args[4], bp=args[5],
                               minMargin=args[6], speed=args[7], kept=args[8], p25=args[9], want=r_, a=a_, b=b_))

    for args in [
        (100, 10000, None, 2, 20),
        (5, 10000, None, 2, 20),
        (100, 2500, None, 2, 20),
        (100, 999, None, 2, 20),
        (100, None, None, 2, 20),
        (100, 10000, 7, 2, 20),
        (None, 10000, None, 2, 20),
        (100, 20000, None, 2, 12),
    ]:
        V["bqty"].append(dict(listedQty=args[0], speed=args[1], depth20=args[2], maxDays=args[3], maxBatch=args[4],
                              want=batch_qty(*args)))

    def add_rise(obs_, spd, lq, today=T, mg=1500, mds=3, mm=1000, cb=500):
        p, tgt, gbp, why = rising_trend(obs_, today, spd, lq, mg, mds, mm, cb)
        V["rise"].append(dict(obs=obs_, today=today, speed=spd, listedQty=lq, minGain=mg, maxDays=mds,
                              minMargin=mm, cutBp=cb, passes=p, target=tgt, gainBp=gbp, why=why))

    good_rise = [[T - 6, 1000], [T - 5, 1050], [T - 4, 1100], [T - 3, 1150], [T - 2, 1300], [T - 1, 1800], [T, 1500]]
    add_rise(good_rise, 5000, 10)
    add_rise(good_rise, 5000, 15)  # exact 3d supply border passes
    add_rise(good_rise, 5000, 16)  # 1 over supply cap fails
    add_rise(good_rise, 999, 1)    # slow seller fails
    add_rise([[T - 6, 1000], [T - 5, 1050], [T - 4, 1100], [T - 3, 1150], [T - 2, 1300], [T - 1, 1450], [T, 1500]], 5000, 10)  # no observed upside (1737 > 1500)
    add_rise([[T - 6, 1000], [T - 5, 1000], [T - 4, 1000], [T - 3, 1000], [T - 2, 1100], [T - 1, 1100], [T, 1100]], 5000, 5)  # +10% < +15%
    add_rise([[T - 6, 1000], [T - 5, 1000], [T - 4, 1000], [T - 3, 1000], [T - 2, 1000], [T - 1, 1400], [T, 1500]], 5000, 5)  # recent[0] not > early
    add_rise([[T - 6, 1000], [T - 5, 1000], [T - 4, 1000], [T - 3, 1000], [T - 2, 1400], [T - 1, 1000], [T, 1500]], 5000, 5)  # recent[1] not > early
    add_rise([[T - 6, 1000], [T - 5, 1000], [T - 4, 1000], [T - 3, 1000], [T - 2, 1500], [T - 1, 1500], [T, 1400]], 5000, 5)  # reversing (<95%)
    add_rise([[T - 6, 1000], [T - 5, 1000], [T - 4, 1000], [T - 3, 1000], [T - 2, 1200], [T - 1, 1200], [T, 2401]], 5000, 5)  # >2x spike
    add_rise([[T - 6, 1000], [T - 5, 1000], [T - 4, 1000], [T - 3, 1000], [T - 2, 1800], [T - 1, 2200], [T, 2501]], 5000, 5)  # >2.5x earlyMed
    add_rise([[T - 6, 50000000000], [T - 5, 55000000000], [T - 4, 60000000000], [T - 3, 65000000000], [T - 2, 75000000000], [T - 1, 85000000000], [T, TOO_BIG]], 5000, 5)  # >= TOO_BIG
    add_rise([[T - 6, 50000000000], [T - 5, 55000000000], [T - 4, 60000000000], [T - 3, 65000000000], [T - 2, 75000000000], [T - 1, 85000000000], [T, TOO_BIG - 1]], 5000, 5, mm=100000)  # need*10000 >= MAX
    add_rise([[T - 6, 1000], [T - 5, 1050], [T - 4, 1100], [T - 3, 1150], [T - 2, 1300], [T - 1, 1800], [T, 1501]], 5000, 10, mm=333)  # ceil margin rounding
    add_rise(good_rise[:-1], 5000, 5)  # 6 days (<7)
    add_rise([[T - 7, 1000], [T - 6, 1050], [T - 5, 1100], [T - 4, 1150], [T - 3, 1300], [T - 2, 1450], [T - 1, 1500]], 5000, 5)  # not today
    add_rise(good_rise, None, 5)
    add_rise(good_rise, 5000, None)

    def add_reset(listings, target, house="faction", trend=None, wall=None):
        w, why = reset_projection(listings, target, house, trend, wall)
        V["reset"].append(dict(listings=listings, target=target, house=house, trend=trend, wall=wall, want=w, why=why))

    add_reset([[500, 10], [700, 10], [1000, 5]], 1000, "faction", 1200, None)
    add_reset([[400, 5], [600, 5], [800, 10], [900, 10], [1000, 10], [1100, 10], [1200, 10]], 1200, "faction", 800, None)
    add_reset([[500, 10], [700, 10], [1000, 5]], 1000, None, None, None)
    add_reset([[500, 10], [700, 10], [1000, 5]], 1200, "faction", 1100, 900)  # wallPrice caps effectiveTarget
    add_reset([[200, 10]], 1000, "faction")  # low risk: be = 3 <= 12 (60%), 0 wall tiers
    add_reset([[800, 10]], 1000, "faction")  # high risk: be = 9 > 8 (80%)
    add_reset([[200, 10], [1000, 20]], 1000, "faction")  # high risk: wallUnits (20) >= 2 * unitsToBuy (20)
    add_reset([[200, 10], [1000, 19]], 1000, "faction")  # low risk: wallUnits (19) < 20, 1 wall tier
    add_reset([[200, 10], [1000, 1], [1100, 1]], 1000, "faction")  # medium risk: 2 wall tiers
    add_reset([[1000, 5]], 1000, "faction")  # nothing below target
    add_reset([[100, 1]], 0, "faction")  # unknown target price
    add_reset([[1, 1]], 1, "neutral")  # effective=1, cut=1 -> netUnit=0 -> no net price
    add_reset([[3100000000000000, 1], [3100000000000000, 1], [3100000000000000, 1]], 3400000000000000, "neutral")  # resetCost >= MAX while line < MAX and grossNet < MAX

    def add_roc(profit, cost, dep, spd, qty):
        w, why = roc_per_day(profit, cost, dep, spd, qty)
        V["roc"].append(dict(profit=profit, cost=cost, deposit=dep, speed=spd, qty=qty, want=w, why=why))

    for args in [(3000, 10000, 500, 500, 1), (3000, 10000, 500, 5000, 1), (3000, 10000, 500, 100, 1),
                 (3000, 10000, 500, 1000, 2), (3000, 10000, 500, 0, 1), (-500, 10000, 500, 500, 1),
                 (-1, 3, 0, 500, 1), (3000, 10000, 500, None, 1), (3000, 10000, 500, -1, 1),
                 (3000, 10000, 500, 500, 0), (3000, 10000, None, 500, 1), (MAX - 1, MAX - 1, 0, 500, 1)]:
        add_roc(*args)

    for historical in (300, 2000, -200):
        w, _ = roc_per_day(3000, 10000, 0, 500, 1, historical)
        V["roc"].append(dict(profit=3000, cost=10000, deposit=0, speed=500, qty=1, historical=historical, want=w))
    add_share(100009, 1000)

    def add_regime(obs, today, trend):
        w, why = regime_state(obs, today, trend)
        V["regime"].append(dict(obs=obs, today=today, trend=trend, want=w, why=why))

    add_regime([[T - 2, 7000], [T - 1, 7500], [T, 7999]], T, 10000)
    add_regime([[T - 2, 8000], [T - 1, 8000], [T, 7000]], T, 10000)
    add_regime([[T - 2, 10001], [T - 1, 10000], [T, 6500]], T, 10000)
    add_regime([[T - 2, 10000], [T - 1, 9500], [T, 7999]], T, 10000)
    add_regime([[T - 2, 10000], [T - 1, 9501], [T, 7999]], T, 10000)
    add_regime([[T - 2, 6900], [T - 1, 6049], [T, 2848]], T, 6999)
    add_regime([[T - 2, 10000], [T - 1, 9000], [T, 8000]], T, 10000)
    add_regime([[T - 2, 10000], [T - 1, 7000], [T, 7000]], T, 10000)
    add_regime([[T - 1, 7000], [T, 6500]], T, 10000)
    add_regime([[T - 14, 5000], [T - 1, 5000], [T, 5000]], T, 10000)
    add_regime([[T - 13, 5000], [T - 1, 5000], [T, 5000]], T, 10000)
    add_regime([[T - 2, 5000], [T - 1, 5000], [T, 5000], [T + 1, 10000]], T, 10000)
    add_regime([[T - 2, 7000], [T - 1, 7000], [T, 7000]], None, 10000)
    add_regime([[T - 2, 7000], [T - 1, 7000], [T, 7000]], T, 0)

    for _ in range(n):
        cur = rnd.choice([rnd.randint(1, 100), rnd.randint(1, 10 ** 6), rnd.randint(1, 10 ** 9)])
        tr = max(1, cur * rnd.choice([80, 84, 85, 86, 100, 130, 300]) // 100 + rnd.randint(-1, 1))
        basis = rnd.choice([0, rnd.randint(0, tr), rnd.randint(0, 2 * tr)])
        qty = rnd.choice([1, rnd.randint(1, 200)])
        goal = rnd.choice([0, 1000, rnd.randint(0, 10 ** 6)])
        add_suggest(cur, tr, basis, qty, goal, rnd.choice([None, 0, rnd.randint(0, 2 * tr)]), rnd.choice([0, 500, 1500, rnd.randint(0, 9999)]))
        own = rnd.random() < 0.6
        out_spd = rnd.choice([None, None, 0, 99, 100, rnd.randint(1, 5000)])
        add_speed(rnd.randint(0, 14), rnd.randint(0, 30) if own else None, rnd.randint(0, 20) if own else None,
                  rnd.choice([None, None, 3, 5, 7, 10, rnd.randint(1, 14)]), out_spd)
        add_risk(rnd.randint(-10 ** 7, 10 ** 7), rnd.randint(0, 10 ** 7), rnd.choice([None, 0, rnd.randint(0, 10 ** 6)]))
        add_risk(rnd.randint(-MAX + 1, MAX - 1), rnd.randint(0, MAX - 1), rnd.randint(0, 2 ** rnd.randint(0, 53)))
        obs = [[T - rnd.randint(-2, 18), rnd.choice([0, rnd.randint(1, 10 ** 6)])] for _ in range(rnd.randint(0, 25))]
        add_pricedays(obs)
        add_burn(rnd.randint(0, 10 ** 7), rnd.choice([1, 100, 1000, 3333, 5000, 10000, rnd.randint(1, 10000)]))
        add_roc(rnd.randint(-10 ** 7, 10 ** 7), rnd.randint(0, 10 ** 7), rnd.choice([0, rnd.randint(0, 10 ** 6)]),
                rnd.choice([0, 100, 500, 2000, rnd.randint(0, 5000)]), rnd.choice([1, 2, 5, 20]))
        add_regime(obs, T, rnd.choice([1000, 500000, rnd.randint(1, 10 ** 6)]))
        en = rnd.randint(0, 50)
        add_postrate(rnd.randint(0, en + 2), en)
        add_ledgerroc(rnd.randint(-10 ** 6, 10 ** 6), rnd.randint(0, 10 ** 6), rnd.randint(0, 10 ** 5),
                      rnd.choice([None, 0, 3600, 86400, 86401, rnd.randint(1, 10 * 86400)]))
        add_cancel(max(1, cur + rnd.randint(-100, 500)), cur, tr, basis, qty, goal,
                   rnd.choice([None, 0, rnd.randint(0, tr)]), rnd.choice([500, 1500]),
                   rnd.randint(0, 5000), rnd.randint(0, 5000))
        add_possize(rnd.randint(0, 10 ** 8), rnd.randint(1, 10 ** 6),
                    rnd.choice([None, 1000, 2000, 5000, 10000]),
                    rnd.choice([None, 0, 99, 100, 500, rnd.randint(100, 10000)]),
                    rnd.choice([None, 1, 2, 7]),
                    rnd.choice([None, 1, 5, 20]))
        add_narb(rnd.randint(1, 10 ** 6), rnd.randint(1, 2 * 10 ** 6), rnd.choice([1, 5, 20]),
                 rnd.choice([None, 1, rnd.randint(1, 10 ** 6)]))
        add_swall(rnd.choice([None, 1, 2, 5, 9, 10, 16, rnd.randint(1, 200)]),
                  rnd.choice([None, None, 0, 100, 500, 5000, 20000]),
                  rnd.choice([None, 5, 10, 20]), rnd.choice([None, 3, 5, 10]),
                  rnd.choice([False, False, True]))
        add_rlow(obs, T, rnd.choice([None, 3, 7, 14]))
        bqty_args = (rnd.choice([None, 0, 1, 5, 50]), rnd.choice([None, 0, 500, 1000, 7500]),
                     rnd.choice([None, 0, 3, 25]), rnd.choice([None, 1, 2, 5]), rnd.choice([None, 5, 15, 20]))
        V["bqty"].append(dict(listedQty=bqty_args[0], speed=bqty_args[1], depth20=bqty_args[2],
                              maxDays=bqty_args[3], maxBatch=bqty_args[4], want=batch_qty(*bqty_args)))
        add_obuy(cur, tr, max(1, tr * rnd.choice([50, 90, 100, 120]) // 100),
                 rnd.choice([None, 0, 2, 10, 30]), rnd.choice([False, False, True]),
                 rnd.choice([None, 500, 5000]))
        rt_args = (cur, rnd.choice([0, 0, 1]), tr, rnd.choice([500, 3500, 4200, 5500]),
                   rnd.choice([None, 0, cur + 50]), rnd.choice([500, 1500]),
                   rnd.choice([None, 1000, 3000]), rnd.choice([None, 500, 2000, 6000]),
                   rnd.choice([None, 5, 8]), max(1, tr * rnd.choice([70, 90, 110]) // 100))
        r_, a_, b_ = buy_route(*rt_args)
        V["route"].append(dict(buy=rt_args[0], age=rt_args[1], trend=rt_args[2], spread=rt_args[3],
                               vendor=rt_args[4], bp=rt_args[5], minMargin=rt_args[6], speed=rt_args[7],
                               kept=rt_args[8], p25=rt_args[9], want=r_, a=a_, b=b_))
        rise_obs = [[T - 6 + j, max(1, 1000 + j * rnd.randint(-50, 250))] for j in range(7)]
        add_rise(rise_obs, rnd.choice([500, 1500, 6000]), rnd.choice([1, 5, 20]))
        rst_list = [[rnd.randint(100, 2000), rnd.randint(1, 15)] for _ in range(rnd.randint(1, 6))]
        add_reset(rst_list, rnd.randint(500, 2500), rnd.choice(["faction", "neutral", None]),
                  rnd.choice([None, rnd.randint(600, 2500)]), rnd.choice([None, rnd.randint(600, 2500)]))
    for _ in range(400):
        qv_p = rnd.choice([-100, 0, 1, 99, 100, 300, rnd.randint(-1000, 100000)])
        qv_mp = rnd.choice([None, 0, 1, 100, 500, rnd.randint(0, 5000)])
        qv_ok, qv_why = qualifies_vendor(qv_p, qv_mp)
        V["qvendor"].append(dict(profit=qv_p, minProfit=qv_mp, ok=qv_ok, why=qv_why))
    for qv_p, qv_mp in [(300, None), (100, None), (99, None), (0, 0), (-1, 0), (1, 0), (1, 1), (500, 500), (499, 500)]:
        qv_ok, qv_why = qualifies_vendor(qv_p, qv_mp)
        V["qvendor"].append(dict(profit=qv_p, minProfit=qv_mp, ok=qv_ok, why=qv_why))
    # Its own generator, so the other vectors stay as they are.
    brnd = random.Random(20261231)
    V["bait"] = []
    cases = [([200, 1, 1450, 18], 200), ([1450, 18, 200, 1], 200), ([200, 2, 1450, 18], 200), ([200, 3, 1450, 18], 200),
             ([200, 1, 200, 1, 1450, 5], 200), ([200, 1, 200, 2, 1450, 5], 200), ([1000, 1, 1249, 5], 1000),
             ([1000, 1, 1250, 5], 1000), ([200, 1], 200), ([200, 1, 1450, 18], 300), ([200, 1, 1450, 18], None),
             ([], 200), ([200, 1, 1450], 200), ([0, 1, 1450, 18], 0), ([200, 0, 1450, 18], 200), ([1, 1, 2, 1], 1),
             ([200, 1, 1450, 1, 900, 1], 200), ([MAX // 4, 1, MAX - 1, 1], MAX // 4)]
    for _ in range(300):
        low = brnd.choice([1, 3, 4, brnd.randint(1, 10 ** 6)])
        rows = [low, brnd.randint(1, 3)]
        for _ in range(brnd.randint(0, 4)):
            rows += [max(1, low * brnd.choice([100, 110, 124, 125, 126, 200]) // 100), brnd.randint(1, 20)]
        cases.append((rows, brnd.choice([low, low, low, low + 1])))
    for rows, cur in cases:
        nxt, units = skip_bait(rows, cur)
        V["bait"].append(dict(rows=rows, current=cur, want=nxt, units=units))
    return V


def main():
    V = build()
    out = ["-- GENERATED by tools/oracle.py from openspec/specs/profit-rules. Do not edit by hand.", "return {"]
    out.append("    remindHours = 4,")
    for k, rows in V.items():
        out.append(f"    {k} = {{")
        for r in rows:
            out.append("        " + lua(r) + ",")
        out.append("    },")
    out.append("}")
    path = sys.argv[1] if len(sys.argv) > 1 else "tests/fixtures/rule_vectors.lua"
    with open(path, "w") as f:
        f.write("\n".join(out) + "\n")
    print(f"wrote {path}: " + ", ".join(f"{k}={len(v)}" for k, v in V.items()))


if __name__ == "__main__":
    main()
