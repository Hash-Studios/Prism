# Prism Revenue Strategy

## Actual Current Revenue

### Play Store Data (Jan 2008 – Feb 2026)
- **Revenue type**: 100% one-time purchases (lifetime premium). Zero recurring subscriptions.
- **Peak month**: Dec 2021 — ₹49,916 (~$600). Correlated with the 37K install spike.
- **2022-2024**: Revenue declined with user base. Small sporadic purchases.
- **Current (2025-2026)**: Effectively **~$0/mo** from Play Store IAP.
- **Ad revenue**: Some AdMob rewarded ads revenue (not shown in Play Store data), estimated ~$20-50/mo.
- **Total current revenue**: **~$0-50/mo**

### Why Revenue Died
1. Lifetime purchase was the only paid option → one-time buyers never pay again
2. User base declined 95% from peak → fewer potential buyers
3. No recurring subscription was ever meaningfully pushed
4. Free users get wallpapers anyway when ads fail → no conversion pressure
5. India-dominant user base with low willingness to pay at old pricing

---

## Target: $10,000/month

### The Math — Working Backwards

$10,000/mo = ~₹8.4 lakhs/mo. Here's what it takes across different scenarios:

**You can't get to $10K/mo with 2K DAU.** The numbers don't work at any conversion rate with India-dominant pricing. **Growth is not optional — it's the primary lever.**

| Scenario | DAU Needed | Pro Conv. | Ad Rev/User/Mo | Monthly Total |
|----------|-----------|-----------|----------------|---------------|
| India-only, current base | 2,000 | 5% | $0.50 | ~$200 |
| 10x growth, India-heavy | 20,000 | 5% | $0.50 | ~$2,000 |
| 50K DAU, 30% Western | 50,000 | 5% | $0.80 | **~$5,500** |
| 50K DAU, 30% Western, better conversion | 50,000 | 8% | $0.80 | **~$8,000** |
| 80K DAU, 30% Western, 8% conv | 80,000 | 8% | $0.80 | **~$12,800** |

**Realistic path to $10K/mo: 50-80K DAU with 30%+ Western users and 5-8% Pro conversion.**

### The Two Things That Matter Most
1. **GROW THE USER BASE 25-40x** (from 2K to 50-80K DAU)
2. **Shift geographic mix** toward US/UK/EU (5-10x higher ARPU)

Everything else (coin economy, better conversion, etc.) is optimization on top of growth.

---

## How to Grow 25-40x

### Growth Engine 1: AI Wallpaper Generation (Viral Loop)
**This is the #1 growth driver.** AI-generated wallpapers are inherently shareable.

- User generates a wallpaper with AI → shares to Instagram/Twitter/TikTok → "Made with Prism" watermark on free tier → friends download Prism
- Target: Each AI generation shared = 0.5-2 new installs (viral coefficient)
- AI generation is the hook that gets **Western users** (US/UK audiences are heavy AI-curious)
- Launch campaign: "Generate your dream wallpaper in 10 seconds" on Reddit r/androidthemes, r/iOSsetups, Product Hunt, Twitter/X

### Growth Engine 2: Setup Sharing (Unique Differentiator)
- No competitor does this well. r/androidthemes (500K members) and r/iOSsetups are massive communities that manually share setups
- Prism can be THE app for setup sharing — deep integration with those communities
- Each shared setup = organic marketing with Prism branding

### Growth Engine 3: Content/SEO/Social
- TikTok/Reels: "Watch me generate this wallpaper with AI" content
- YouTube Shorts: Setup showcases, "Top 10 wallpapers this week"
- SEO: "AI wallpaper generator", "free wallpaper app" — high-volume keywords
- Influencer seeding: Send Pro access to Android/iOS customization YouTubers

### Growth Engine 4: ASO (App Store Optimization)
- Rename/rebrand listing to emphasize AI: "Prism — AI Wallpapers & Setups"
- Target keywords: "AI wallpaper", "wallpaper generator", "phone setup", "aesthetic wallpaper"
- A/B test screenshots showing AI generation flow
- Target US/UK/EU store listings specifically

### Growth Targets

| Milestone | DAU | Timeline | Revenue Est. |
|-----------|-----|----------|-------------|
| Current | ~2,000 | Now | ~$0-50/mo |
| 3.0 Launch + AI | 5,000-10,000 | Month 1-2 | $500-1,500/mo |
| Post viral push (Reddit, PH, social) | 20,000-30,000 | Month 3-4 | $2,000-4,000/mo |
| Sustained growth + Western expansion | 50,000+ | Month 6-9 | $6,000-8,000/mo |
| Optimized conversion + creator flywheel | 60,000-80,000 | Month 9-12 | **$10,000+/mo** |

---

## Revenue Model (Unchanged Core — Simplified)

### Subscriptions: 2 Tiers + Lifetime

| Tier | Price (India) | Price (US) | Billing |
|------|--------------|------------|---------|
| **Free** | $0 | $0 | — |
| **Pro** | ₹99/mo | $3.99/mo | Monthly or Annual (2 months free) |
| **Lifetime** | ₹1,999 (Play), ₹2,999 (App Store) | $79.99 | One-time |

**Annual Pro**: ₹999/yr (~₹83/mo) / $39.99/yr (~$3.33/mo)

**Prices since 2026-12-19:**

- Lifetime went from $29.99 to $79.99, so it no longer costs less than annual.
- Play sold v3 Pro only in the US, India and Ethiopia. Monthly, annual (with the 7-day trial offer) and lifetime are now on sale in all 174 Play regions.
- Country prices on both stores: countries with a World Bank price level of 0.75 or more keep the store's converted price. Lower-income countries pay about (1 + price level) / 2 of it. India keeps the prices it had before this change on each store (App Store lifetime was already ₹2,999). On iOS, no country got a higher subscription price, and existing subscribers keep their price.
- Weekly test: `prism_v3_pro_weekly` ($4.99 US, ₹119 India) is in offering `v3_weekly` (weekly, annual, lifetime). RevenueCat experiment "Weekly vs monthly plan (v3)" serves it on the `pro_paywall` placement to half of new customers on app 3.40.0 and later. The app reads that placement and falls back to `v3_default` (`PurchasesService.proOffering`).
- RevenueCat sends Meta a `QualifiedTrial` event 12 hours after a trial starts, if the trial is still set to renew.

### What Each Tier Gets

| Feature | Free | Pro / Lifetime |
|---------|------|----------------|
| Browse all wallpapers | Yes | Yes |
| Premium collections | Locked | Unlocked |
| Download wallpapers | Costs Prism Coins | Free (unlimited) |
| AI wallpaper generation | Costs Prism Coins, with a watermark | Costs half the Prism Coins, no watermark |
| Wallpaper filters | Basic only | All filters |
| Auto wallpaper rotation | Not available | Included |
| Upload wallpapers | 3/week limit | Unlimited |
| Upload review speed | Standard queue | Priority review |
| Ads | Watch ads to earn coins | No ads |
| PRO badge | No | Yes |
| Setups | Browse only | Create & share |
| Daily Prism Coins bonus | — | One free spin a day, 20 to 100 coins |

---

## Prism Coins (The Universal Free-Tier Currency)

### How to EARN

| Action | Coins | Notes |
|--------|-------|-------|
| **Watch a rewarded ad** | +10 | Primary earn method. Unlimited/day. |
| **Daily login** | +5 | Just open the app |
| **7-day streak complete** | +25 bonus | Resets after day 7 |
| **First wallpaper upload** | +50 | One-time |
| **Refer a friend** | +100 | On signup & verification |
| **Complete profile** | +25 | One-time |

### How to SPEND

| Action | Cost | Notes |
|--------|------|-------|
| **Download wallpaper** | -5 | ~1 ad watch |
| **Download premium wallpaper** | -15 | ~2 ad watches |
| **AI generation** | -20 | ~2 ad watches |
| **Apply premium filter** | -5 | Per wallpaper |
| **Unlock premium preview (24hr)** | -10 | Temporary access |

### Pro Users & Coins
- Pro users **bypass coins** for downloads, live styles, filters, premium previews and the auto-rotate pass
- Pro users **pay half the coins** for AI wallpapers, photo tools, drop walls and drop packs. No AI wallpaper is included for free (`proBypassActions` and `proDiscountActions` in `functions/src/economy.ts`)
- Pro users get **one free spin a day**, worth 20 to 100 coins

### The Free User Loop
```
Want something → Have coins? → Yes → Spend → Done
                             → No  → Watch ad (+10 coins) → Spend
                                   → OR upgrade to Pro
```

---

## Rewarded Ads (The Only Ad Type)

No banners. No interstitials. Only opt-in rewarded videos → Prism Coins.

| Surface | Where |
|---------|-------|
| **"Earn Coins" button** | Download sheet, AI screen, coin balance area |
| **"Watch & Download"** | Quick shortcut when coins are low |

If ad fails: "Try again later or upgrade to Pro." **No free fallback.**

---

## Revenue Breakdown at $10K/mo Target (60-80K DAU)

### Assumptions
- 60-80K DAU, 30% Western (US/UK/EU), 70% India/SEA/MENA
- Pro conversion: 5-8%
- Average Pro price: ~$2.50/mo blended (India pulls avg down)
- Rewarded ad eCPM: $3-5 India, $10-20 US/UK
- Free users watch avg 3-5 ads/day (coin economy drives this)

### Revenue Mix

| Stream | Monthly | % of Total | How |
|--------|---------|------------|-----|
| **Pro subscriptions** | $5,000-6,000 | 50-55% | 3,000-4,000 Pro users × $1.50-2.50 avg |
| **Lifetime purchases** | $500-1,000 | 5-10% | 15-30 purchases/mo × $20-35 avg |
| **Rewarded ads** | $3,000-4,000 | 30-35% | 50-60K free users × 3-5 ads/day × $2-5 eCPM |
| **Coin packs (future IAP)** | $500-1,000 | 5-10% | Optional — adds upside |
| **Total** | **$9,000-12,000** | 100% | |

### Revenue by Geography

| Region | % of Users | % of Revenue | Why |
|--------|-----------|-------------|-----|
| India/SEA | 60-70% | 25-30% | High volume, low ARPU ($0.05-0.10/user/mo) |
| US/UK/EU | 20-30% | 55-65% | Lower volume, high ARPU ($0.50-1.00/user/mo) |
| MENA/Other | 10% | 10% | Mid-range |

**This is why Western user growth is critical.** 30% of users = 60% of revenue.

---

## Fastest Path to $10K/mo — Action Plan

### Month 0-1: Ship 3.0 with AI + Coins
- [ ] Implement Prism Coins system
- [ ] Implement AI wallpaper generation (the growth feature)
- [ ] Revamp subscription tiers (Free / Pro / Lifetime)
- [ ] "Made with Prism" watermark on free AI-generated wallpapers (viral loop)
- [ ] Fix deep linking (sharing must work for viral growth)
- [ ] Daily login streak for coins

### Month 1-2: Launch & Initial Growth Push
- [ ] Product Hunt launch
- [ ] Reddit campaign: r/androidthemes, r/iOSsetups, r/wallpapers, r/Android, r/apple
- [ ] Post AI-generated wallpaper showcases on Twitter/X, Instagram
- [ ] Reach out to 10-20 Android/iOS customization YouTubers for reviews
- [ ] ASO optimization: "AI wallpaper generator" keywords, new screenshots showing AI
- [ ] **Target: 5-10K DAU, $500-1,500/mo**

### Month 2-4: Content + Viral Optimization
- [ ] TikTok/Reels content: "Generate wallpapers with AI" short-form videos
- [ ] Optimize AI sharing flow (one-tap share to Instagram Stories with Prism branding)
- [ ] A/B test Pro paywall (when to show, what to emphasize)
- [ ] Add "Wall of the Day" with push notification (retention)
- [ ] Launch auto wallpaper rotation (Pro feature, retention driver)
- [ ] **Target: 20-30K DAU, $2,000-4,000/mo**

### Month 4-6: Western Market Push
- [ ] Localized store listings for US/UK/EU
- [ ] Partner with setup/customization influencers in Western markets
- [ ] Facebook/Instagram ads targeting US/UK wallpaper & customization interests (if ROI-positive)
- [ ] Add trending/popular wallpapers feed (discovery for new users)
- [ ] **Target: 40-50K DAU, $5,000-7,000/mo**

### Month 6-9: Optimize & Scale
- [ ] Creator fund launch (content flywheel)
- [ ] Coin purchase packs (additional revenue stream)
- [ ] Setup marketplace
- [ ] Referral system with coin rewards (organic growth loop)
- [ ] Optimize ad eCPM (mediation, multiple ad networks)
- [ ] **Target: 60-80K DAU, $8,000-12,000/mo**

---

## Critical Success Factors

### Must-Haves (without these, $10K is impossible)
1. **AI generation feature** — this is the growth engine. Without it, no viral loop, no Western users, no differentiation.
2. **Working share/deep links** — sharing is broken today. Fix Firebase Dynamic Links replacement first.
3. **Western market presence** — India-only will never hit $10K at India ARPU. Need 20-30% US/UK/EU users.
4. **Pro subscription** — recurring revenue is the foundation. One-time purchases won't scale.

### Force Multipliers (accelerate timeline)
- "Made with Prism" watermark → every shared AI wallpaper is free marketing
- Setup sharing on Reddit → taps into existing large communities with zero ad spend
- Coin economy → drives 3-5x more ad watches per user vs current model
- AI generation quality → if output is genuinely good, word-of-mouth does the marketing

### Risks
| Risk | Mitigation |
|------|-----------|
| AI generation costs eat into margin | Use efficient models (SDXL Turbo, etc.), set daily limits, cache popular prompts |
| Western users don't discover the app | Paid UA on Instagram/TikTok targeting customization interests |
| Low Pro conversion (<3%) | A/B test paywall timing, offer 7-day free trial, show Pro benefits contextually |
| Ad fill rate issues in India | Add mediation (AdMob + Unity Ads + Meta Audience Network) |

---

## Key Metrics to Track

| Metric | Current | Month 3 Target | Month 6 Target | Month 9 Target |
|--------|---------|----------------|----------------|----------------|
| DAU | ~2,000 | 10,000 | 30,000 | 60,000+ |
| Monthly Revenue | ~$0-50 | $1,000+ | $4,000+ | **$10,000+** |
| Pro conversion | 0% | 3% | 5% | 6-8% |
| Western users % | ~5% | 15% | 25% | 30%+ |
| Ads/user/day | ~0.5 | 2-3 | 3-4 | 4-5 |
| AI generations/day | 0 | 5,000 | 20,000 | 50,000+ |
| ARPU (blended) | ~$0.02 | $0.10 | $0.13 | **$0.15+** |

---

## Creator Economy (Phase 3 — After $5K/mo)

| Component | How It Works |
|-----------|-------------|
| **Creator Fund** | Top creators earn Prism Coins based on engagement |
| **Premium Creator Content** | Creators mark wallpapers as premium → Pro-only or coin-gated |
| **Tip Jar** | Users tip creators with Prism Coins |
| **Setup Marketplace** | Creators sell premium setups for Prism Coins |

Revenue split: 70% creator / 30% Prism

---

## Coin-Specific Features (Post-Launch Enhancements)

| Feature | Description |
|---------|------------|
| **Coin Doubler events** | Weekend 2x ad rewards. Drives engagement spikes. |
| **Achievement coins** | Milestones: first download, 10th upload, 100 favorites |
| **Coin packs (IAP)** | ₹29-199 / $0.99-6.99 purchasable coin bundles |
| **Leaderboard rewards** | Monthly coin bonuses for top creators |
| **Coin gifting** | Send coins to friends / tip creators |
