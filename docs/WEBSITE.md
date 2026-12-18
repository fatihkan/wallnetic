# wallnetic.app

The `site/` folder is the whole website:
- static HTML and CSS;
- one small script for the demo desktop;
- our own media;
- no build step, no web fonts and no third-party requests.

## Pages

| Path | Content |
|------|---------|
| `/` | The product page:<br>• hero with the Mac App Store badge, GitHub link, requirements line and rating line<br>• a demo Mac desktop<br>• compatibility (Intel, Apple silicon, macOS 13–27)<br>• four reasons and a list of other features<br>• FAQ<br>• final call to action |
| `/support/` | Contact (`support@wallnetic.app`, GitHub Issues) and common questions |
| `/guides/` | Index of the guide pages |
| `/guides/video-wallpaper-mac/` | How to use your own video as the Mac wallpaper, in four steps |
| `/guides/aerial-wallpaper-stops-moving/` | Why the macOS Aerial wallpaper comes to rest on the desktop, and how to keep motion there |
| `/privacy` | Redirects to `PRIVACY.md` on `main`, so the policy has one source |
| `/support/issues`, `/github`, `/app-store` | Short redirects. `/app-store` goes to the campaign link `site-redirect`. |
| `/sitemap.xml`, `/robots.txt` | Every page for search engines. Update `lastmod` when a page changes. |
| any other path | `404.html` |

### Files

| File | Role |
|------|------|
| `site.css` | Shared styles for every page. Light by default, dark with the system. Glass surfaces use `backdrop-filter` with a solid fallback and honour Reduce Transparency. |
| `site.js` | The demo desktop:<br>• the desktop clock and menu bar clock show the visitor's time<br>• the wallpaper video plays only with Reduce Motion off, and pauses off screen or in a hidden tab<br>• the Calm Mode button holds it<br>The page works without it. |
| `media/lagoon.mp4` | The demo wallpaper: the MIT-licensed `catalog/media/lagoon.mp4`, remuxed with `+faststart` (same video stream, about 350 KB) |
| `media/*.jpg` | The poster (first frame) and two stills for the per-display card |
| `img/og.jpg` | The 1200×630 share image, a capture of the demo desktop |

The home page also carries `SoftwareApplication` JSON-LD with name, category, macOS and processor requirements, a free offer and the license. It is a data block, so the CSP does not need to allow it. Keep it in step with the page. Its store addresses stay plain, without a campaign. It carries no `aggregateRating`: Google's review snippet rules do not allow ratings collected on another website, and ours come from the App Store.
| `img/mac-app-store-badge*.svg` | Apple's official Mac App Store badges, black and white, unmodified and self-hosted |

All media is Wallnetic's own (see `catalog/media/README.md`). Never use
third-party artwork, characters or brands on the site. The App Store
screenshots in `docs/assets/` contain some, so they are not reused here.

Redirects are in `site/_redirects` and stay temporary (302), so the site can
host its own pages later. `site/_headers` sets a strict Content Security Policy:
only the site's own styles, script, images and media (`media-src 'self'`). It
also sends `Strict-Transport-Security`.

## The page heading

The `h1` of the home page has two lines: "Live wallpapers for Mac" in the look
of an eyebrow, then the slogan. Keep the first line: it is the phrase people
search for. The page title is "Wallnetic: live video wallpapers for Mac".

## The rating line

Below the requirements, the hero shows the App Store rating as plain text with
a link to the store:

- The figures come from App Store Connect > Ratings and Reviews, with
  "All Countries or Regions" chosen. On 2026-12-14: 4.4 out of 5, 156 ratings.
- Update the line at each release, and whenever the average changes by 0.1.
- Each country's store page shows only that country's ratings, so the line
  says "worldwide".

## Campaign links

Every link to the Mac App Store carries a campaign, so App Store Connect >
Analytics > Acquisition > Campaigns shows what each place brings. The links
have the form the Campaigns page generates ("Generate a Campaign Link"):

```
https://apps.apple.com/app/apple-store/id6760347328?pt=119283143&ct=<campaign>&mt=8
```

`pt` is the provider id of the developer account and `ct` the campaign, up to
30 characters. Apple redirects the link to the store page and keeps both.

| Campaign | Where |
|----------|-------|
| `site-nav` | Download button in the home page's top bar |
| `site-hero` | Mac App Store badge in the hero |
| `site-rating` | The rating line |
| `site-final` | Mac App Store badge in the final call to action |
| `site-footer` | Footer of the home page |
| `site-support` | Support page, top bar and footer |
| `site-404` | The 404 page |
| `site-redirect` | `wallnetic.app/app-store` |
| `github-readme` | Both store links in `README.md` |
| `github-release` | Reserved for the store link in GitHub release notes |

A campaign appears in App Store Connect only after at least 5 Apple Accounts
have installed the app through it. Give a new place a new name, and add it
here.

## Store and app links

These addresses are meant for App Store Connect and the app:

- Marketing URL: `https://wallnetic.app`
- Support URL: `https://wallnetic.app/support/`
- Privacy Policy URL: `https://wallnetic.app/privacy`

Settings > About in the app links to `https://wallnetic.app` and
`mailto:support@wallnetic.app`. Cloudflare Email Routing forwards the support
address.

Every `mailto:` link on the site sits between `<!--email_off-->` and
`<!--email_on-->`. Without them, Cloudflare Email Obfuscation rewrites the link
to `/cdn-cgi/l/email-protection`, which search engines report as a 404.

## Hosting

Cloudflare Pages, project `wallnetic`, with the custom domains `wallnetic.app`
and `www.wallnetic.app`. A redirect rule on the zone ("www to wallnetic.app",
under Rules > Redirect Rules) sends every `www.wallnetic.app` address to the
same path on `wallnetic.app` with a 301 and keeps the query. Deploy the folder
as it is:

```sh
CLOUDFLARE_API_TOKEN=… CLOUDFLARE_ACCOUNT_ID=… \
  npx wrangler@4.151.0 pages deploy site --project-name wallnetic --branch main
```

The token needs Cloudflare Pages edit access on the account. Never commit it.

Link to `wallnetic.app`, never to `wallnetic.pages.dev`: some Turkish internet
providers answer `*.pages.dev` lookups with a block page, while the custom
domain resolves normally.

Everything used is on Cloudflare's free plan: Pages direct uploads (no builds),
DNS, Email Routing, one redirect rule, and the `_redirects` and `_headers` files. The site uses no
Workers, Functions or paid add-ons.

## Content rules

Guide pages answer one question each, in plain HTML without structured data.
They describe what macOS and the App Store version of Wallnetic do today,
name no other wallpaper apps, and link to each other and to the Mac App Store.
Check a guide again when macOS or the app changes the behaviour it describes.

The site follows the same rules as the release text: describe what the App
Store version does, give no CPU, energy or savings figures, and do not
advertise unreleased or unavailable features.
