/* Shared realistic SellThat dataset, charts, and Decision/CLI Export engine */
window.SellThatEval = (function () {
  const STORAGE_KEY = 'sellthat_ux_eval_v1';

  // Realistic Classic Era / WoW Forever market snapshot (copper values)
  // Rules: projected profits rounded down to silver; realized exact copper; unknown is null.
  const DATA = {
    meta: {
      realm: 'WoW Forever (Faction AH · 5% cut)',
      scanFreshText: 'Auctionator 18m ago · OutsidePrices 2h ago',
      scanStaleText: 'Auctionator 31h ago (Stale) · OutsidePrices 29h ago',
      carriedGold: 5200000, // 520g
      budgetPct: 10,
      budgetCap: 520000,    // 52g (10% of carried gold)
      budgetUsed: 384000,   // 38g 40s
      preset: 'Balanced (5d · 50s · 20% · 10% budget)'
    },

    sellReady: [
      {
        id: 12363, name: 'Arcane Crystal', quality: 'uncommon', icon: '💎', qty: 3, stackNote: null,
        unitBasis: 0, basisLabel: 'Looted (vendor 50s)', vendorUnit: 5000,
        currentUnit: 540000, trendUnit: 560000, suggestUnit: 539999,
        projectedProfit: 1524000, // +152g 40s (actually let's keep numbers grounded for Classic/Forever)
        // Let's use realistic ~54g each -> 3x54g = 162g - 5% (8.1g) - 1.5g vendor = 152g 40s
        marginPct: 980, conf: 'High', days: 14, spread: '11%', age: '18m ago',
        source: 'Auctionator + OutsidePrices', bought: false, speed: '1.2 / day (own history)',
        mine: { posts: 9, sold: 8, expired: 1, realized: '+384g 15s 40c', avgDays: '0.8d' },
        trend: { '7d': [54, 55, 56, 55.5, 56.5, 54.5, 54], '30d': [51, 52, 54, 55, 56, 57, 55, 56, 54.5, 54], '90d': [46, 49, 52, 54, 56, 55, 57, 55, 54] },
        trendLine: 56
      },
      {
        id: 12811, name: 'Righteous Orb', quality: 'uncommon', icon: '🔮', qty: 2, stackNote: null,
        unitBasis: 210000, basisLabel: 'Bought to resell (21g)', vendorUnit: 5000,
        currentUnit: 330000, trendUnit: 340000, suggestUnit: 329999,
        projectedProfit: 207000, // +20g 70s
        marginPct: 49, conf: 'High', days: 14, spread: '14%', age: '18m ago',
        source: 'Auctionator + OutsidePrices', bought: true, speed: '0.7 / day (own history)',
        mine: { posts: 6, sold: 5, expired: 1, realized: '+54g 80s 10c', avgDays: '1.3d' },
        trend: { '7d': [33, 34, 34.5, 33.8, 34.2, 33.5, 33], '30d': [30, 31, 32.5, 34, 34.5, 33.8, 34.2, 33.5, 33], '90d': [28, 30, 32, 33, 34, 35, 34, 33.5, 33] },
        trendLine: 34
      },
      {
        id: 13465, name: 'Mountain Silversage', quality: 'common', icon: '🌿', qty: 20, stackNote: 'Stages stack of 20',
        unitBasis: 0, basisLabel: 'Looted (vendor 5s)', vendorUnit: 500,
        currentUnit: 14500, trendUnit: 15000, suggestUnit: 14499,
        projectedProfit: 265000, // +26g 50s
        marginPct: 2650, conf: 'High', days: 14, spread: '9%', age: '18m ago',
        source: 'Auctionator', bought: false, speed: '3.4 / day (own history)',
        mine: { posts: 18, sold: 17, expired: 1, realized: '+192g 40s 00c', avgDays: '0.4d' },
        trend: { '7d': [1.45, 1.48, 1.52, 1.50, 1.49, 1.46, 1.45], '30d': [1.35, 1.40, 1.45, 1.50, 1.52, 1.49, 1.48, 1.46, 1.45], '90d': [1.20, 1.32, 1.42, 1.48, 1.52, 1.49, 1.45] },
        trendLine: 1.50
      },
      {
        id: 14344, name: 'Large Brilliant Shard', quality: 'rare', icon: '✨', qty: 4, stackNote: null,
        unitBasis: 0, basisLabel: 'Disenchanted (vendor 0c)', vendorUnit: 0,
        currentUnit: 52000, trendUnit: 54000, suggestUnit: 51999,
        projectedProfit: 197000, // +19g 70s
        marginPct: null, conf: 'High', days: 12, spread: '12%', age: '18m ago',
        source: 'Auctionator', bought: false, speed: '1.1 / day (own history)',
        mine: { posts: 11, sold: 10, expired: 1, realized: '+89g 12s 50c', avgDays: '0.9d' },
        trend: { '7d': [5.2, 5.4, 5.5, 5.3, 5.4, 5.2, 5.2], '30d': [5.0, 5.1, 5.3, 5.4, 5.5, 5.3, 5.4, 5.2, 5.2], '90d': [4.8, 5.0, 5.2, 5.4, 5.3, 5.4, 5.2] },
        trendLine: 5.4
      },
      {
        id: 13444, name: 'Major Mana Potion', quality: 'common', icon: '🧪', qty: 10, stackNote: 'Stages 2 stacks of 5',
        unitBasis: 21000, basisLabel: 'Bought to resell (2g 10s)', vendorUnit: 1200,
        currentUnit: 32000, trendUnit: 33000, suggestUnit: 31999,
        projectedProfit: 94000, // +9g 40s
        marginPct: 44, conf: 'Medium', days: 6, spread: '18%', age: '18m ago',
        source: 'Auctionator', bought: true, speed: 'Sale speed unknown (6/14d)',
        mine: { posts: 2, sold: 2, expired: 0, realized: '+14g 10s 00c', avgDays: '1.1d' },
        trend: { '7d': [3.1, 3.2, 3.4, 3.3, 3.25, 3.2, 3.2], '30d': [2.9, 3.0, 3.2, 3.4, 3.3, 3.25, 3.2], '90d': [2.8, 3.0, 3.2, 3.3, 3.2] },
        trendLine: 3.3
      }
    ],

    sellHold: [
      {
        id: 13466, name: 'Plaguebloom', quality: 'common', icon: '🍄', qty: 20,
        currentUnit: 12000, trendUnit: 16500, dropPct: 27, extraIfWait: 85000,
        reason: 'Hold: current price (1g 20s) is 27% below usual trend (1g 65s). Waiting protects +8g 50s.',
        conf: 'High', days: 14, age: '18m ago',
        trend: { '7d': [1.65, 1.68, 1.62, 1.66, 1.64, 1.58, 1.20], '30d': [1.58, 1.62, 1.65, 1.68, 1.64, 1.62, 1.20], '90d': [1.50, 1.60, 1.65, 1.66, 1.20] },
        trendLine: 1.65
      },
      {
        id: 16203, name: 'Greater Eternal Essence', quality: 'uncommon', icon: '⚡', qty: 3,
        currentUnit: 41000, trendUnit: 52000, dropPct: 21, extraIfWait: 31000,
        reason: 'Hold: current price (4g 10s) is 21% below usual trend (5g 20s). Waiting protects +3g 10s.',
        conf: 'High', days: 13, age: '18m ago',
        trend: { '7d': [5.2, 5.1, 5.3, 5.2, 5.0, 4.9, 4.1], '30d': [5.0, 5.1, 5.2, 5.3, 5.1, 4.9, 4.1], '90d': [4.8, 5.0, 5.2, 5.1, 4.1] },
        trendLine: 5.2
      }
    ],

    sellVendor: [
      {
        id: 14047, name: 'Runecloth Bandage', quality: 'common', icon: '🩹', qty: 20,
        vendorTotal: 40000, ahNetTotal: 34200, savedCopper: 5800,
        reason: 'Vendor pays 4g 00s. AH nets 3g 42s after 5% cut & deposit.'
      },
      {
        id: 13446, name: 'Major Healing Potion', quality: 'common', icon: '❤️', qty: 10,
        vendorTotal: 15000, ahNetTotal: 13800, savedCopper: 1200,
        reason: 'Vendor pays 1g 50s. AH nets 1g 38s after 5% cut & deposit.'
      }
    ],

    sellWaiting: [
      { id: 19774, name: 'Souldarite', quality: 'uncommon', icon: '🪨', qty: 1, days: 2, need: 5, currentUnit: 85000, reason: 'Price seen on 2 days. Your setting requires 5 days.' },
      { id: 12808, name: 'Essence of Undeath', quality: 'uncommon', icon: '💀', qty: 2, days: 3, need: 5, currentUnit: 29000, reason: 'Price seen on 3 days. Your setting requires 5 days.' }
    ],

    buyFlips: [
      {
        id: 13464, name: 'Golden Sansam', quality: 'common', icon: '🌼', qty: 20,
        buyUnit: 5200, trendUnit: 8400, totalCost: 104000, projectedProfit: 55000,
        marginPct: 52, riskRatio: '53s / 1g', pctOfTrend: 62,
        conf: 'High', days: 14, spread: '13%', age: '18m ago',
        source: 'Auctionator + OutsidePrices', speed: '2.1 / day (own history)',
        mine: { posts: 14, sold: 13, expired: 1, realized: '+48g 60s 00c', avgDays: '0.7d' },
        trend: { '7d': [0.84, 0.85, 0.83, 0.86, 0.84, 0.82, 0.52], '30d': [0.80, 0.82, 0.84, 0.85, 0.86, 0.83, 0.84, 0.52], '90d': [0.76, 0.80, 0.84, 0.85, 0.83, 0.52] },
        trendLine: 0.84
      },
      {
        id: 14256, name: 'Felcloth', quality: 'common', icon: '🧵', qty: 6,
        buyUnit: 21000, trendUnit: 33000, totalCost: 126000, projectedProfit: 61000,
        marginPct: 48, riskRatio: '48s / 1g', pctOfTrend: 64,
        conf: 'High', days: 14, spread: '16%', age: '18m ago',
        source: 'Auctionator + OutsidePrices', speed: '0.8 / day (own history)',
        mine: { posts: 8, sold: 7, expired: 1, realized: '+62g 10s 20c', avgDays: '1.2d' },
        trend: { '7d': [3.3, 3.25, 3.35, 3.3, 3.2, 3.25, 2.1], '30d': [3.1, 3.2, 3.3, 3.35, 3.28, 3.3, 3.25, 2.1], '90d': [2.9, 3.1, 3.3, 3.35, 3.25, 2.1] },
        trendLine: 3.3
      },
      {
        id: 12359, name: 'Thorium Bar', quality: 'common', icon: '🧱', qty: 20,
        buyUnit: 4200, trendUnit: 6400, totalCost: 84000, projectedProfit: 37000,
        marginPct: 44, riskRatio: '44s / 1g', pctOfTrend: 66,
        conf: 'High', days: 14, spread: '10%', age: '18m ago',
        source: 'Auctionator', speed: '4.5 / day (own history)',
        mine: { posts: 22, sold: 21, expired: 1, realized: '+94g 30s 00c', avgDays: '0.5d' },
        trend: { '7d': [0.64, 0.65, 0.64, 0.63, 0.65, 0.64, 0.42], '30d': [0.60, 0.62, 0.64, 0.65, 0.64, 0.63, 0.64, 0.42], '90d': [0.58, 0.61, 0.64, 0.65, 0.64, 0.42] },
        trendLine: 0.64
      },
      {
        id: 14343, name: 'Small Brilliant Shard', quality: 'rare', icon: '🔷', qty: 5,
        buyUnit: 14000, trendUnit: 21500, totalCost: 70000, projectedProfit: 31000,
        marginPct: 44, riskRatio: '43s / 1g', pctOfTrend: 65,
        conf: 'Medium', days: 11, spread: '21%', age: '18m ago',
        source: 'Auctionator', speed: 'Sale speed unknown (11/14d)',
        mine: { posts: 0, sold: 0, expired: 0, realized: '0g', avgDays: '—' },
        trend: { '7d': [2.1, 2.2, 2.15, 2.1, 2.2, 2.15, 1.4], '30d': [2.0, 2.1, 2.15, 2.2, 2.15, 2.1, 1.4], '90d': [1.9, 2.05, 2.15, 2.2, 1.4] },
        trendLine: 2.15
      }
    ],

    buyOutsideBudget: [
      { id: 13468, name: 'Black Lotus', quality: 'uncommon', icon: '🪷', qty: 1, buyUnit: 680000, trendUnit: 1020000, projectedProfit: 289000, reason: 'Cost (68g) exceeds remaining buying limit (13g 60s).' },
      { id: 12800, name: 'Azerothian Diamond', quality: 'uncommon', icon: '💠', qty: 2, buyUnit: 180000, trendUnit: 270000, projectedProfit: 153000, reason: 'Cost (36g) exceeds remaining buying limit (13g 60s).' }
    ],

    finance: {
      characters: ['All Realm (2 chars)', 'Bankalt (Level 5)', 'Mainchar (Level 60)'],
      weekRealized: 1185240,   // +118g 52s 40c
      weekProjected: 1124000,  // +112g 40s 00c
      accuracyPct: 105,
      matchedSales: 24,
      unmatchedSales: 3,
      sources: [
        { name: 'AH Sales', copper: 1482050, color: '#4ade80' },
        { name: 'AH Purchases', copper: -468000, color: '#f87171' },
        { name: 'AH Fees & Deposits', copper: -74100, color: '#fbbf24' },
        { name: 'Vendor', copper: 184290, color: '#60a5fa' },
        { name: 'Loot & Quests', copper: 81400, color: '#c078ff' },
        { name: 'Repairs & Mail', copper: -20400, color: '#a8a398' }
      ],
      daily: [12.4, 18.2, 9.5, 24.1, 16.8, 22.0, 15.5]
    }
  };

  function fmtMoney(copper, projected) {
    if (copper == null) return 'unknown';
    const neg = copper < 0;
    let abs = Math.abs(copper);
    if (projected) {
      // Round projected down to silver
      abs = Math.floor(abs / 100) * 100;
    }
    const g = Math.floor(abs / 10000);
    const s = Math.floor((abs % 10000) / 100);
    const c = abs % 100;
    const parts = [];
    if (g > 0) parts.push(`${g}g`);
    if (s > 0 || (g > 0 && !projected && c > 0)) parts.push(`${s}s`);
    if (!projected && (c > 0 || parts.length === 0)) parts.push(`${c}c`);
    if (parts.length === 0) parts.push('0s');
    return (neg ? '-' : '') + parts.join(' ');
  }

  function fmtSigned(copper, projected) {
    if (copper == null) return 'unknown';
    return (copper > 0 ? '+' : '') + fmtMoney(copper, projected);
  }

  function qualityColor(q) {
    if (q === 'uncommon') return 'var(--q-uncommon)';
    if (q === 'rare') return 'var(--q-rare)';
    if (q === 'epic') return 'var(--q-epic)';
    return 'var(--q-common)';
  }

  function sparkSVG(pts, color = '#60a5fa', w = 64, h = 20) {
    const max = Math.max(...pts), min = Math.min(...pts), span = Math.max(0.01, max - min);
    const coords = pts.map((v, i) => `${(i / Math.max(1, pts.length - 1)) * w},${h - 2 - ((v - min) / span) * (h - 4)}`).join(' ');
    return `<svg width="${w}" height="${h}" viewBox="0 0 ${w} ${h}"><polyline fill="none" stroke="${color}" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" points="${coords}"/></svg>`;
  }

  function zoneChartSVG(pts, trendVal, mode = 'buy') {
    const buyCut = trendVal * 0.70;
    const holdCut = trendVal * 0.85;
    const max = Math.max(...pts, trendVal) * 1.08;
    const min = Math.min(...pts, buyCut) * 0.88;
    const span = Math.max(0.01, max - min);
    const w = 320, h = 96;
    const yOf = v => h - 10 - ((v - min) / span) * (h - 20);
    const coords = pts.map((v, i) => `${8 + (i / Math.max(1, pts.length - 1)) * (w - 16)},${yOf(v)}`).join(' ');
    const ty = yOf(trendVal);
    const zy = yOf(mode === 'buy' ? buyCut : holdCut);
    const lastX = w - 8, lastY = yOf(pts[pts.length - 1]);
    const zoneFill = mode === 'buy' ? 'rgba(74,222,128,0.10)' : 'rgba(251,191,36,0.10)';
    const zoneStroke = mode === 'buy' ? '#4ade80' : '#fbbf24';
    const dotFill = mode === 'buy' ? '#4ade80' : (pts[pts.length - 1] < holdCut ? '#fbbf24' : '#60a5fa');
    return `<svg viewBox="0 0 ${w} ${h}" width="100%" height="${h}" style="display:block">
      <rect x="8" y="${zy}" width="${w - 16}" height="${Math.max(2, h - 10 - zy)}" fill="${zoneFill}"/>
      <line x1="8" y1="${ty}" x2="${w - 8}" y2="${ty}" stroke="#f0c05a" stroke-dasharray="4 3" stroke-width="1.1"/>
      <line x1="8" y1="${zy}" x2="${w - 8}" y2="${zy}" stroke="${zoneStroke}" stroke-dasharray="2 3" stroke-width="1" opacity="0.75"/>
      <polyline fill="none" stroke="#60a5fa" stroke-width="2" stroke-linejoin="round" points="${coords}"/>
      <circle cx="${lastX}" cy="${lastY}" r="3.8" fill="${dotFill}" stroke="#0a0b0e" stroke-width="1.2"/>
    </svg>`;
  }

  // ---- Decision Schema ----
  const DECISIONS = [
    {
      id: 'base_prototype',
      title: '1. Base Architecture (Winning Prototype)',
      why: 'Sets the primary mental model for /st and the Auction House interface.',
      options: [
        { value: 'proto1_autopilot', label: 'Prototype 1: Gold Autopilot — Guided action queue & plain-English verdicts (simplest)' },
        { value: 'proto2_profit_desk', label: 'Prototype 2: Profit Desk — Split master-detail list + visual price-zone inspector (most transparent)' },
        { value: 'proto3_express_dock', label: 'Prototype 3: Express AH Dock — Zero-tab-switch AH dock + lightweight /st planner (fastest at AH)' },
        { value: 'hybrid', label: 'Hybrid — Combine elements across prototypes (describe in notes below)' }
      ],
      default: 'proto3_express_dock'
    },
    {
      id: 'ah_posting_flow',
      title: '2. Primary AH Selling Flow',
      why: 'How you move from seeing a profitable bag item to clicking Post in Auctionator.',
      options: [
        { value: 'both_dock_and_tab', label: 'Both: Always-visible Sell-Next Dock on Auctionator Selling + full SellThat AH tab (Recommended)' },
        { value: 'dock_first', label: 'Dock-first: Slim Sell/Flip Dock attached to AH, expand tab only on demand' },
        { value: 'tab_only', label: 'Dedicated SellThat AH tab only (no extra dock bar around the AH window)' }
      ],
      default: 'both_dock_and_tab'
    },
    {
      id: 'hold_crash_ux',
      title: '3. How "Hold" Items (Price < 85% of Trend) Appear',
      why: 'Prevents panic-selling into a temporary AH dump, directly protecting gold profit.',
      options: [
        { value: 'separate_hold_group', label: 'Dedicated "Hold — Wait for Rebound" group showing extra gold protected (Recommended)' },
        { value: 'inline_amber_badge', label: 'Inline amber "Hold" badge in main Sell list (still stageable if player wants quick gold)' },
        { value: 'collapsed_disclosure', label: 'Collapsed disclosure row at bottom of Sell list' }
      ],
      default: 'separate_hold_group'
    },
    {
      id: 'vendor_routing',
      title: '4. Vendor-Beats-AH Visibility',
      why: 'Stops players from losing gold to 5% AH cut + deposit when NPC vendors pay more.',
      options: [
        { value: 'vendor_quick_group', label: 'Compact "Sell to Vendor Instead" summary group showing copper saved (Recommended)' },
        { value: 'vendor_collapsed', label: 'Collapsed disclosure row at bottom of Sell list' }
      ],
      default: 'vendor_quick_group'
    },
    {
      id: 'flip_ranking',
      title: '5. Buy-to-Resell (Flip) Ranking & Budget UX',
      why: 'Maximizes gold return on limited capital with one-click Auctionator Shopping handoff.',
      options: [
        { value: 'risk_plus_meter', label: 'Rank by Profit per 1g at Risk + visual Budget Meter + 1-click "Write Shopping List" (Recommended)' },
        { value: 'total_profit_simple', label: 'Rank by Total Gold Profit + simple text budget cap' }
      ],
      default: 'risk_plus_meter'
    },
    {
      id: 'chart_depth',
      title: '6. Price Trend Visualization',
      why: 'Balances instant trust in buy/sell prices against screen space on Classic Era.',
      options: [
        { value: 'zone_chart_inspector', label: 'Visual Price Zone Chart (Trend + ≤70% Buy Zone / <85% Hold Zone) on select/expand (Recommended)' },
        { value: 'inline_sparkline_only', label: 'Compact inline sparkline only (no expanded chart)' },
        { value: 'numbers_only', label: 'Numbers & badges only (maximum compactness)' }
      ],
      default: 'zone_chart_inspector'
    },
    {
      id: 'standalone_landing',
      title: '7. Standalone Window (/st) Default View',
      why: 'What you see first when opening /st outside the Auction House.',
      options: [
        { value: 'action_overview', label: 'Gold Overview banner (Sell + Buy totals + Realized) above Sell queue (Recommended)' },
        { value: 'sell_tab', label: 'Direct to Sell (Your Bags) tab' },
        { value: 'remember_last', label: 'Remember last opened tab' }
      ],
      default: 'action_overview'
    },
    {
      id: 'client_adaptation',
      title: '8. Classic Era (804×339) vs WoW Forever (784×502)',
      why: 'Classic Era AH panel is 163px shorter than Forever.',
      options: [
        { value: 'auto_adapt', label: 'Auto-adapt: Compact/Dock-forward on Era, Full Split/Detail on Forever (Recommended)' },
        { value: 'unified_compact', label: 'Single compact layout on both clients for identical muscle memory' }
      ],
      default: 'auto_adapt'
    },
    {
      id: 'stale_reminder',
      title: '9. Stale Scan & Companion Sync Reminder',
      why: 'Fresh prices prevent missed flips and bad projections.',
      options: [
        { value: 'inline_action_banner', label: 'Dismissible amber action banner with 1-click "Open Auctionator Scan" (Recommended)' },
        { value: 'header_dot_only', label: 'Subtle header status pill (click for details)' }
      ],
      default: 'inline_action_banner'
    }
  ];

  function loadDecisions() {
    const defaults = {};
    DECISIONS.forEach(d => { defaults[d.id] = d.default; });
    defaults.notes = '';
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) return defaults;
      return Object.assign(defaults, JSON.parse(raw));
    } catch {
      return defaults;
    }
  }

  function saveDecisions(state) {
    try { localStorage.setItem(STORAGE_KEY, JSON.stringify(state)); } catch {}
  }

  function buildPayload(state) {
    const resolved = {};
    DECISIONS.forEach(d => {
      const opt = d.options.find(o => o.value === state[d.id]) || d.options[0];
      resolved[d.id] = { value: opt.value, label: opt.label };
    });
    return {
      schema: 'sellthat-ux-decisions/v1',
      decidedAt: new Date().toISOString(),
      decisions: resolved,
      notes: (state.notes || '').trim()
    };
  }

  function buildCliPrompt(state) {
    const p = buildPayload(state);
    const lines = [
      'Implement these SellThat UI design decisions:',
      ''
    ];
    DECISIONS.forEach(d => {
      const chosen = p.decisions[d.id];
      lines.push(`- ${d.title}: ${chosen.value} (${chosen.label})`);
    });
    if (p.notes) {
      lines.push('');
      lines.push(`Additional notes / hybrid instructions:`);
      lines.push(p.notes);
    }
    lines.push('');
    lines.push('Keep existing Settings v4 intact unless a decision above requires a new setting.');
    return lines.join('\n');
  }

  let toastTimer = null;
  function toast(msg) {
    let el = document.getElementById('st-toast');
    if (!el) {
      el = document.createElement('div');
      el.id = 'st-toast';
      el.className = 'toast';
      document.body.appendChild(el);
    }
    el.textContent = msg;
    el.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove('show'), 2500);
  }

  function mountDecisionDrawer() {
    if (document.getElementById('st-decision-drawer')) return;
    const backdrop = document.createElement('div');
    backdrop.id = 'st-drawer-backdrop';
    backdrop.className = 'drawer-backdrop';
    backdrop.onclick = closeDrawer;

    const drawer = document.createElement('aside');
    drawer.id = 'st-decision-drawer';
    drawer.className = 'decision-drawer';
    drawer.innerHTML = `
      <div class="drawer-head">
        <div>
          <h2>Design Decisions &amp; CLI Export</h2>
          <p>Choices sync across all 3 prototypes. Copy the CLI prompt when ready.</p>
        </div>
        <button class="btn-ghost" onclick="SellThatEval.closeDrawer()">✕ Close</button>
      </div>
      <div class="drawer-body" id="st-drawer-body"></div>
      <div class="drawer-foot">
        <div style="display:flex;gap:6px;flex-wrap:wrap">
          <button class="btn-decision-trigger" onclick="SellThatEval.copyCliPrompt()">📋 Copy CLI Prompt</button>
          <button class="btn-ghost" onclick="SellThatEval.copyJson()">Copy JSON</button>
          <button class="btn-ghost" onclick="SellThatEval.downloadJson()">⬇ Download JSON</button>
        </div>
        <button class="btn-ghost" onclick="SellThatEval.resetDecisions()" style="font-size:11px">Reset defaults</button>
      </div>
    `;
    document.body.appendChild(backdrop);
    document.body.appendChild(drawer);
    renderDrawerBody();
  }

  function renderDrawerBody() {
    const body = document.getElementById('st-drawer-body');
    if (!body) return;
    const state = loadDecisions();
    let html = '';
    DECISIONS.forEach(d => {
      html += `<div class="dec-card">
        <div class="dec-card-title">${d.title}</div>
        <div class="dec-card-why">${d.why}</div>
        <div class="dec-options">
          ${d.options.map(opt => {
            const checked = state[d.id] === opt.value;
            return `<label class="dec-opt ${checked ? 'selected' : ''}">
              <input type="radio" name="dec_${d.id}" value="${opt.value}" ${checked ? 'checked' : ''}
                onchange="SellThatEval.setDecision('${d.id}', '${opt.value}')">
              <span>${opt.label}</span>
            </label>`;
          }).join('')}
        </div>
      </div>`;
    });

    html += `<div class="dec-card">
      <div class="dec-card-title">10. Hybrid Mix / Custom Tweaks (Optional)</div>
      <div class="dec-card-why">Example: "Use Prototype 3's AH Dock + Prototype 2's Split Inspector for /st, and keep Prototype 1's Hold card."</div>
      <textarea class="dec-textarea" id="st-dec-notes" placeholder="Add specific preferences, hybrid mixes, or new settings you want..." oninput="SellThatEval.setNotes(this.value)">${(state.notes || '').replace(/</g, '&lt;')}</textarea>
    </div>`;

    html += `<div class="dec-card">
      <div class="dec-card-title">CLI Export Preview</div>
      <div class="dec-card-why">Paste this directly back into your CLI session for Antigravity to act on.</div>
      <div class="cli-preview" id="st-cli-preview"></div>
    </div>`;

    body.innerHTML = html;
    updatePreview();
  }

  function updatePreview() {
    const el = document.getElementById('st-cli-preview');
    if (!el) return;
    el.textContent = buildCliPrompt(loadDecisions());
    // Also update any inline preview on index.html if present
    const hubEl = document.getElementById('hub-cli-preview');
    if (hubEl) hubEl.textContent = el.textContent;
  }

  function setDecision(id, val) {
    const state = loadDecisions();
    state[id] = val;
    saveDecisions(state);
    renderDrawerBody();
    window.dispatchEvent(new CustomEvent('sellthat-decisions-changed', { detail: state }));
  }

  function setNotes(val) {
    const state = loadDecisions();
    state.notes = val;
    saveDecisions(state);
    updatePreview();
  }

  function resetDecisions() {
    try { localStorage.removeItem(STORAGE_KEY); } catch {}
    renderDrawerBody();
    window.dispatchEvent(new CustomEvent('sellthat-decisions-changed', { detail: loadDecisions() }));
    toast('Decisions reset to recommended defaults.');
  }

  function openDrawer(preselectProto) {
    mountDecisionDrawer();
    if (preselectProto) {
      setDecision('base_prototype', preselectProto);
    } else {
      renderDrawerBody();
    }
    document.getElementById('st-drawer-backdrop').classList.add('open');
    document.getElementById('st-decision-drawer').classList.add('open');
  }

  function closeDrawer() {
    const b = document.getElementById('st-drawer-backdrop');
    const d = document.getElementById('st-decision-drawer');
    if (b) b.classList.remove('open');
    if (d) d.classList.remove('open');
  }

  function copyText(text, okMsg) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(() => toast(okMsg)).catch(() => fallbackCopy(text, okMsg));
    } else {
      fallbackCopy(text, okMsg);
    }
  }

  function fallbackCopy(text, okMsg) {
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.style.position = 'fixed';
    ta.style.opacity = '0';
    document.body.appendChild(ta);
    ta.select();
    try { document.execCommand('copy'); toast(okMsg); } catch { toast('Copy failed — select from preview box.'); }
    document.body.removeChild(ta);
  }

  function copyCliPrompt() {
    copyText(buildCliPrompt(loadDecisions()), 'Copied CLI prompt! Paste it into the CLI to apply your choices.');
  }

  function copyJson() {
    copyText(JSON.stringify(buildPayload(loadDecisions()), null, 2), 'Copied decisions JSON to clipboard.');
  }

  function downloadJson() {
    const blob = new Blob([JSON.stringify(buildPayload(loadDecisions()), null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = 'sellthat-ux-decisions.json';
    a.click();
    URL.revokeObjectURL(url);
    toast('Downloaded sellthat-ux-decisions.json');
  }

  function renderStudioBar(activePage) {
    const links = [
      { id: 'hub', href: 'index.html', label: 'Compare & Decide' },
      { id: 'p1', href: 'proto-1-gold-autopilot.html', label: '1. Gold Autopilot' },
      { id: 'p2', href: 'proto-2-profit-desk.html', label: '2. Profit Desk' },
      { id: 'p3', href: 'proto-3-express-dock.html', label: '3. Express AH Dock' }
    ];
    return `
      <div class="studio-left">
        <a class="studio-brand" href="index.html"><span class="studio-badge">ST</span>SellThat UX Lab</a>
        <nav class="studio-nav">
          ${links.map(l => `<a href="${l.href}" class="${activePage === l.id ? 'active' : ''}">${l.label}</a>`).join('')}
        </nav>
      </div>
    `;
  }

  return {
    DATA,
    DECISIONS,
    fmtMoney,
    fmtSigned,
    qualityColor,
    sparkSVG,
    zoneChartSVG,
    loadDecisions,
    saveDecisions,
    buildPayload,
    buildCliPrompt,
    setDecision,
    setNotes,
    resetDecisions,
    openDrawer,
    closeDrawer,
    copyCliPrompt,
    copyJson,
    downloadJson,
    toast,
    mountDecisionDrawer,
    renderStudioBar
  };
})();
