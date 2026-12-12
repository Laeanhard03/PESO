# Capstone Architecture & Free-Tier Limits

**Project:** PESO JobKonek
**Purpose:** One-page reference for Chapter 3 (Methodology) and defense slides.
**Stack decision:** Single-stack deployment (no separate Python/FastAPI service) to minimize
cost, operational surface, and defense questions.

---

## 1. System Architecture

```
                         ┌─────────────────────────────────────┐
                         │        Job Seeker / Admin           │
                         │   Flutter Web / React (browser)     │
                         └───────────────────┬─────────────────┘
                                             │ HTTPS
                         ┌───────────────────▼─────────────────┐
                         │   Frontend Host — Vercel (Hobby)    │
                         │   Static build + global CDN         │
                         └───────────────────┬─────────────────┘
                                             │ REST /api
                         ┌───────────────────▼─────────────────┐
                         │   Node.js Backend — Vercel Functions│
                         │   Express API · auth · validation   │
                         │   PDF merge · Excel report · mail   │
                         └───────┬───────────────────┬─────────┘
                                 │                   │
                 ┌───────────────▼──────┐   ┌────────▼─────────────────┐
                 │  MongoDB Atlas (M0)  │   │  Gemini API (Free Tier)  │
                 │  profiles · jobs ·   │   │  semantic match · scoring│
                 │  applications ·      │   │  embeddings · PDF read   │
                 │  GridFS documents    │   └──────────────────────────┘
                 └──────────────────────┘
                                 │
                 ┌───────────────▼──────────────┐
                 │  Email API (Resend / Brevo)  │
                 │  application + report mail   │
                 └──────────────────────────────┘
```

### Data flow (application → PESO)

1. Job seeker fills in the PESO form and builds/attaches a resume.
2. Frontend uploads to the Node API (authenticated via Firebase ID token).
3. Node stores profile, application, and PDFs in MongoDB Atlas / GridFS.
4. Node calls Gemini (with key rotation + fallback) for match score / extraction.
5. On "Send to PESO", Node merges the two PDFs and sends one email.
6. Status moves atomically: `not_sent → sending → sent / failed` (one send per application).

---

## 2. Component & Cost Table

| Layer        | Technology                  | Free Plan            | Cost             |
|--------------|-----------------------------|----------------------|------------------|
| Frontend     | Flutter/React web           | Vercel Hobby         | $0               |
| Backend      | Node.js + Express           | Vercel Hobby         | $0               |
| Database     | MongoDB Atlas M0            | Free forever         | $0               |
| AI / Matching| Gemini API                  | Free tier (no card)  | $0               |
| Email        | Resend / Brevo              | Free email tier      | $0               |
| Auth         | Firebase Authentication     | Spark (free)         | $0               |

**Total for capstone scope: $0 (no credit card required for the core stack).**

---

## 3. Free-Tier Limits (memorize these)

| Service              | Resource              | Free limit                         | What happens past the limit                 |
|----------------------|-----------------------|------------------------------------|---------------------------------------------|
| Vercel Hobby         | Fast Data Transfer    | 100 GB / month                     | Paused up to 30 days (site shows 503)       |
| Vercel Hobby         | Function Invocations  | 1,000,000 / month                  | Paused up to 30 days                        |
| Vercel Hobby         | Active CPU            | 4 CPU-hours / month                | Paused up to 30 days                        |
| Vercel Hobby         | Provisioned Memory    | 360 GB-hours / month               | Paused up to 30 days                        |
| Vercel Hobby         | Commercial use        | **Not allowed**                    | Must upgrade to Pro ($20/mo)                |
| MongoDB Atlas M0     | Storage               | 512 MB (docs + indexes)            | Throttled / cannot write more               |
| MongoDB Atlas M0     | Throughput            | ~100 operations / sec              | Atlas throttles the connection              |
| MongoDB Atlas M0     | Connections           | 500                                | New connections queue/fail                  |
| MongoDB Atlas M0     | Idle cluster          | Paused after 30 days of inactivity | Must resume manually                        |
| MongoDB Atlas M0     | Backups               | Off by default                     | Enable separately (~$0.10/day)              |
| Gemini free tier     | Flash-Lite            | ~15 RPM · ~500 requests/day        | HTTP 429 RESOURCE_EXHAUSTED (retry later)   |
| Gemini free tier     | Gemini Flash          | ~5 RPM · ~20 requests/day          | HTTP 429                                    |
| Gemini free tier     | Gemini Embeddings     | ~1,000 requests/day                | HTTP 429                                    |
| Gemini free tier     | Data usage            | Prompts may be used to improve Google products | Privacy limitation (see §5)      |
| Resend / Brevo free  | Emails                | ~100/day (Resend) or ~300/day (Brevo) | Send rejected until next day             |

> Numbers reflect vendor docs/pricing as of December 2026. Vendor limits change; confirm
> before the actual defense and keep a screenshot as appendix evidence.

---

## 4. Upgrade Path (para sa "paano kung dumami ang users?")

| Trigger                                  | From            | To                    | Approx. cost        |
|------------------------------------------|-----------------|-----------------------|---------------------|
| Storage near 512 MB / slow queries       | Atlas M0        | Flex → M10            | ~$8–30 → ~$57 / mo  |
| Need Atlas Vector Search (native index)  | Flex (unsupported) | M10+               | from ~$57 / mo      |
| Vercel becomes commercial / hits caps    | Hobby           | Pro                   | $20 / mo            |
| AI quota too low for live traffic        | Gemini Free     | Tier 1 (prepay $5)    | pay-per-token       |
| Many applicants → email bottleneck      | Inline send     | Background queue + email API | +hosting for worker |
| Need native vector search at scale       | compute in app  | Atlas Vector Search   | M10+                |

Engineering note: the current system already uses **atomic status claiming**, **Gemini key
rotation + second-model fallback**, and **graceful 429 handling**, so the app degrades
predictably instead of crashing when a limit is reached.

---

## 5. Known Limitations & Future Work (state this proactively)

1. **Data privacy on free AI tier** — Gemini free tier may use inputs to improve Google's
   products. For real PESO personal data, move to a paid AI tier (no training) or an
   on-premise open model (e.g., multilingual-E5).
2. **512 MB Atlas storage** — resumes/PESO forms in GridFS can fill this quickly in real use;
   plan for Flex/M10 or object storage before production.
3. **Free-tier AI quota** — 20–500 requests/day is fine for a demo, not for a live office;
   upgrade or add request caching/queueing.
4. **Serverless time limits & cold starts** — long jobs (PDF merge, big Excel report) stay
   under the 300 s function limit, but a persistent worker is the correct long-term design.
5. **No app-wide rate limiting yet** — relies on platform limits; add per-user throttling for
   production.

---

## 6. Defense Q&A Cheat Sheet

**Q: Libre ba talaga? May hidden bayad?**
A: Oo, $0 sa Vercel Hobby, Atlas M0, Gemini free tier, at libreng email API. Nagbabayad lang
kapag: ginawang commercial ang Vercel ($20/mo), lumampas 512 MB ang Atlas (Flex ~$8–30/mo),
o kailangan ng mas mataas na AI quota ($5 prepay). Sa capstone scope, hindi lalampas dito.

**Q: Bakit isang backend lang, hindi FastAPI + E5?**
A: Ang self-hosted E5 (FastAPI) ay nangangailangan ng hiwalay na server. Sa 2026, bayad na
ang Hugging Face Docker Spaces (~$9/mo), at ang Render free ay 512 MB/0.1 CPU at **blocked
ang SMTP**. Ang Gemini free embeddings ay sapat para sa semantic matching, may key rotation
at fallback, at isang stack lang — mas mura, mas simple, mas madaling i-maintain.

**Q: Paano kapag maraming gumamit?**
A: Alam namin ang limits (100 ops/sec Atlas, 1M Vercel invocations, ~500 AI requests/day) at
may dokumentadong upgrade path. Atomic ang updates at may graceful 429 handling, kaya
predictable ang degradation. Ang email ang unang bottleneck → ilalagay sa background queue.

**Q: Privacy ng applicant data?**
A: Kinikilala namin na ang Gemini free tier ay maaaring gamitin ng Google sa product
improvement. Para sa tunay na PESO data: paid AI tier o on-prem E5. Nakalista ito bilang
limitasyon at future work.

**Q: Bakit MongoDB, hindi SQL?**
A: Magkakaiba ang form (NSRP, resume, MRQ answers) — document model ang bagay. Managed at
libre sa simula, at may malinaw na migration path kapag kailangan ng transactions.

---

## 7. One-slide summary (copy to slide)

- **Architecture:** Client → Vercel (frontend + Node API) → MongoDB Atlas + Gemini + Email API.
- **Cost:** $0 for capstone (free tiers, no card).
- **Strengths:** managed services, atomic sends, AI fallback/rotation, single stack.
- **Limits:** Atlas 512 MB / 100 ops·s⁻¹; Vercel 1M invocations; Gemini ~500 req/day.
- **Mitigations:** documented upgrade path (Flex/M10, Pro, Tier 1), queue for email, caching.
- **Future work:** on-prem/paid AI for privacy, object storage, dedicated worker.
