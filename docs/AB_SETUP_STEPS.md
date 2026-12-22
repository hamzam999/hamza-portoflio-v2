# A/B test setup: steps for the owner

Do these once. Nothing here deploys automatically. Replace the placeholders in CAPITALS.

Hosting on your own EC2 server with Nginx instead of Vercel: follow `ab-nginx/README.md` for steps 1 to 3 and 5 to 6. Step 4 (GA4 and GTM) stays the same. The variant A tracking (step 7) is in `hamza-modern-portfolio` PR 7.

Terms: **A** = the classic site (repo `hamza-modern-portfolio`, branch `master`). **B** = the redesign (repo `hamza-portoflio-v2`, branch `master`). **Router** = the small project in `ab-router/` (it lives in both repos; deploy it from the v2 repo).

## 0. Before you start
- Merge status: the main session merges `claude/master-i18n` (A with new games, five languages and the switch button) into `master` after the P9 work. Check that `master` of `hamza-modern-portfolio` has the new arcade and `/de/` pages before deploying.
- Decide the production domain (for example `erhamza.tech`). It will point at the router, not at A or B.
- You need a Vercel account with access to both GitHub repos.

## 1. Deploy A and B as separate Vercel projects
1. Vercel dashboard, **Add New Project**, import `hamzam999/hamza-modern-portfolio`. Name it `portfolio-a`. Production branch `master`. Framework Vite, build command `npm run build`, output `dist` (these come from `vercel.json`).
2. Add env var `VITE_AB_SWITCH` = `1` (Production and Preview). It turns on the "Try the new version" button.
3. Deploy. Note the production URL, for example `https://portfolio-a.vercel.app` (this is `A_ORIGIN`).
4. Repeat for `hamzam999/hamza-portoflio-v2`, name `portfolio-b`, production branch `master`, same build settings, env var `VITE_AB_SWITCH` = `1`. Note the URL (`B_ORIGIN`).
5. Optional but recommended: in both projects, Settings, Deployment Protection, turn Vercel Authentication OFF for Production (otherwise the router cannot fetch them).
6. Check both URLs open on their own and look right.

## 2. Deploy the router
1. Vercel, **Add New Project**, import `hamzam999/hamza-portoflio-v2` a second time. Name it `portfolio-router`.
2. Settings, General, **Root Directory** = `ab-router`. Framework preset **Other**.
3. Settings, Environment Variables (Production):
   - `A_ORIGIN` = URL of `portfolio-a` (no trailing slash)
   - `B_ORIGIN` = URL of `portfolio-b`
   - `AB_SPLIT_B` = `0` (test OFF: everyone gets A). Set to `50` later to start the test.
   - `AB_FORCE` = leave empty (set `a` or `b` as a kill switch)
   - `SEO_VARIANT` = `a` (robots, sitemap and llms files always come from A)
4. Deploy. Open `https://ROUTER_URL/__ab`: it must show `ok` and `A_ORIGIN`/`B_ORIGIN` as configured (no secrets are shown).
5. Open `https://ROUTER_URL/`: you should see variant A.
6. Force B to check it: `https://ROUTER_URL/?variant=b` shows the redesign and sets a cookie. `?variant=a` goes back.

## 3. Point the domain at the router
1. Router project, Settings, Domains, add `erhamza.tech` and `www.erhamza.tech`.
2. If the domain is currently attached to the old project, remove it there first (Settings, Domains). Update DNS only if Vercel asks (A record `76.76.21.21` or the CNAME it shows).
3. Wait for the certificate, then open `https://erhamza.tech`: it must show A, and `https://erhamza.tech/de/` the German A page.
4. Keep `portfolio-a.vercel.app` and `portfolio-b.vercel.app` as they are (the router rewrites to them).

## 4. Google Analytics 4 and GTM (so the results can be read)
Both variants must use the SAME GTM container and the SAME GA4 measurement ID.
1. GTM (tagmanager.google.com), your container:
   - Variables: create a **Data Layer Variable** named `dlv - ab_variant` with Data Layer Variable Name `ab_variant`.
   - Edit the **GA4 Configuration** tag: under Fields to Set add `user_properties` or, in the newer UI, **User properties**: name `ab_variant`, value `{{dlv - ab_variant}}`.
   - Triggers: create a **Custom Event** trigger for each event name: `ab_assignment`, `ab_switch`, `cta_start_project`, `cta_hire_me`, `email_copy`, `email_click`, `linkedin_click`, `project_open`, `scroll_75`, `time_60s`. For each, create a **GA4 Event** tag with the same event name, your GA4 configuration tag, and event parameters `ab_variant` = `{{dlv - ab_variant}}`, `page_locale` and `project_slug` (create matching Data Layer Variables for those two).
   - Preview with Tag Assistant on the router URL, then **Submit/Publish**.
2. GA4 (analytics.google.com), Admin:
   - Custom definitions, **Create custom dimension**: scope **User**, name `ab_variant`, user property `ab_variant`. Create a second one with scope **Event**, event parameter `ab_variant`.
   - Events: mark `cta_start_project`, `cta_hire_me`, `email_copy`, `email_click` as **key events** (the toggle in Admin, Events). These four make up the primary metric "contact intent".
3. Read the results (after a few days of data): Explore, **Free form**. Rows: `ab_variant` (user scope). Values: Users, Sessions, Engagement rate, Key events, Key events per user. Add a comparison on `ab_variant`.
4. Significance: GA4 does not compute it. Use `node ab-router/scripts/significance.mjs` with the counts (users and users with a contact event per variant), or any two-proportion z-test calculator. Suggested rule: at least 1,000 visitors per variant or 4 weeks, whichever comes later.

## 5. Start the test
1. Router, Settings, Environment Variables: `AB_SPLIT_B` = `50`, redeploy.
2. Test with a private window: reload several times with the cookie cleared; you should see both variants across new sessions, and the same variant for a returning visitor.
3. Test the buttons: A shows "Try the new version", B shows "Switch to the classic version". They set the choice for that browser.

## 6. Stop or roll back
- Kill switch: set `AB_FORCE` = `a` (or `b`) and redeploy: everybody gets that variant immediately. While `AB_FORCE` is set, the switch buttons do nothing (the router ignores `?variant=`), so clear it before testing the buttons.
- Make B the default after it wins: set `AB_SPLIT_B` = `100` (and `SEO_VARIANT` = `b` when you want robots/sitemap/llms from B), or point the domain at `portfolio-b` directly and remove the router.
- Emergency: remove the domain from the router project and add it back to `portfolio-a`.

## 7. Optional: events on variant A
Variant A (classic) does not send the contact-intent events by default. A ready snippet exists at `ab-router/a-snippet/ab-a.js`. Add it to A only if you want those events measured on A as well (without it, compare B against A using the router's counts and GA4 page views). Ask me to apply it when you decide.

## Checklist
- [ ] A deployed with `VITE_AB_SWITCH=1`
- [ ] B deployed with `VITE_AB_SWITCH=1`
- [ ] Router deployed, `/__ab` is ok, `?variant=a|b` works
- [ ] Domain points to the router, HTTPS works
- [ ] GTM tags published, GA4 custom dimensions and key events created
- [ ] `AB_SPLIT_B=50` set when you are ready
