# ab-nginx: the A/B split on your own server (EC2)

Same split as `ab-router/` (the Vercel option), done by Nginx on one EC2 instance. Each version stays its own repo and
deploys on its own:

| Variant | Repo | Workflow | Folder on the server |
|---|---|---|---|
| A, classic | `hamza-modern-portfolio` | `.github/workflows/deploy-ec2.yml` | `/var/www/portfolio/a/current` |
| B, redesign | `hamza-portoflio-v2` | `.github/workflows/deploy-ec2.yml` | `/var/www/portfolio/b/current` |

Each push to `master` builds that repo with `VITE_AB_SWITCH=1`, uploads `dist/` to `releases/<commit>` and switches the
`current` link in one step, so visitors never see a half-uploaded site. The last 5 releases stay for rollback.

Nginx (`portfolio-ab.conf`) picks `a` or `b` per request, with the rules of `ab-router/src/decide.ts`:

1. `robots.txt`, `sitemap*.xml`, `llms*.txt` (also under `/ar /de /es /fr`) always come from A.
2. Kill switch `$ab_force` = `a` or `b`: everybody gets that variant.
3. `?variant=a` or `?variant=b`: that variant, and the `ab_variant` cookie is set (QA and the "switch version" links).
4. Cookie `ab_variant`: sticky.
5. Bots, link previews, Lighthouse: A, no cookie.
6. New visitors: 50/50 while `$ab_split_on` is `1`. While it is `0` (the default), everyone gets A and no cookie.

Responses carry `X-AB-Variant`, `Vary: Cookie`, `Cache-Control` (hashed `/assets/` one year, media one week, HTML
`no-cache`) and the security headers from `vercel.json`. `/__ab` shows the current settings as JSON.

Test the config locally (needs `nginx` and `curl`, touches only a temp folder): `bash ab-nginx/test-config.sh`.

## One-time server setup

Replace `EC2_IP` with the instance's Elastic IP.

1. EC2: Ubuntu 24.04, an Elastic IP, security group open for 22 (your IP only), 80 and 443.
2. Packages: `sudo apt update && sudo apt install -y nginx certbot python3-certbot-nginx rsync`
3. Deploy user and folders:
   ```
   sudo adduser --disabled-password --gecos "" deploy
   sudo mkdir -p /var/www/portfolio/a/releases /var/www/portfolio/b/releases
   sudo chown -R deploy:deploy /var/www/portfolio
   ```
4. Deploy key (on your PC): `ssh-keygen -t ed25519 -f portfolio-deploy -N ""`. Put `portfolio-deploy.pub` in
   `/home/deploy/.ssh/authorized_keys` on the server (folder 700, file 600, owner deploy).
5. Nginx: copy `portfolio-ab.conf` to `/etc/nginx/conf.d/`, remove the default site
   (`sudo rm /etc/nginx/sites-enabled/default`), then `sudo nginx -t && sudo systemctl reload nginx`.
6. GitHub, in BOTH repos, Settings, Secrets and variables, Actions:
   - Variables: `EC2_DEPLOY` = `true`, `EC2_HOST` = `EC2_IP`, `EC2_USER` = `deploy`, `VITE_GTM_ID`, `VITE_CLARITY_ID`
     (the same IDs in both repos).
   - Secrets: `EC2_SSH_KEY` = contents of `portfolio-deploy`, `EC2_KNOWN_HOSTS` = output of
     `ssh-keyscan -t ed25519 EC2_IP`.
7. Run each workflow once (Actions, Deploy to EC2, Run workflow). Then check from your PC:
   `curl -H "Host: erhamza.tech" "http://EC2_IP/?variant=b" -I` shows `X-AB-Variant: b`.
8. DNS: point `erhamza.tech` and `www.erhamza.tech` (A records) at `EC2_IP`, and remove the domain from the Vercel
   project. Then `sudo certbot --nginx -d erhamza.tech -d www.erhamza.tech` (adds HTTPS and renews by itself).
9. GA4 and GTM: section 4 of `docs/AB_SETUP_STEPS.md` (unchanged).

## Start, stop, roll back

- Start the test: in `/etc/nginx/conf.d/portfolio-ab.conf` set `$ab_split_on` to `default 1;`, then
  `sudo nginx -t && sudo systemctl reload nginx`. Change the `50%` in `split_clients` for another share.
- Pause new assignments: `default 0;` again. Visitors who already have a cookie keep their version.
- Kill switch: `$ab_force` `default "a";` (or `"b"`), reload.
- Roll back one version: `cd /var/www/portfolio/a && ln -sfn releases/<older commit> current.tmp && mv -Tf current.tmp current`.
- B wins: set `$ab_force` to `"b"`, or later point the server's root straight at `/var/www/portfolio/b/current`.
