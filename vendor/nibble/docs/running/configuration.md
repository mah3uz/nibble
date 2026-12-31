---
id: running-configuration
title: Configuration
description: Where each kind of setting lives — config/nibble.yml, the environment and credentials, and the control
  panel — and every key each one takes.
order: 1
---

# Configuration

Nibble reads settings from four places, each for a different kind of thing. Getting that split right is most of
what keeps a site easy to run.

After reading this guide, you will know:

- Which settings go in a file, which in the environment, and which in the Control Plane.
- Which Rails settings Nibble needs, and where they are written.
- Every key `config/nibble.yml` takes.
- How image presets work.
- What is checked before a site serves.

## 1. Four places

| Where | For | In git? |
|---|---|---|
| `config/nibble.yml` | how the site behaves: theme, URL, locales, upload rules | **yes** |
| Rails' own `config/` | how the application runs: time zone, mail delivery, storage, jobs, security headers | **yes** |
| the environment and credentials | secrets, and addresses that differ per machine | credentials yes, `.env` no |
| the Control Plane | what a person changes without a deploy | it lives in the database |

The rule of thumb: **if changing it should be reviewed, it belongs in a file. If it is a secret, it belongs in
credentials or the environment. If a colleague should be able to change it on a Tuesday afternoon, it belongs in
the Control Plane.**

## 2. config/nibble.yml

Written once by the installer and yours from then on. It holds **only what you have set** — everything else has a
default in code, so the file stays short. Tidewater's:

```yaml
default: &default
  theme: tidewater
  url: https://tidewater.example
  locales:
    - code: en
      default: true
      url_prefix: ""
  outbound:
    allowed_hosts: [api.crm.example]
    secrets: [crm_token]

development:
  <<: *default

test:
  <<: *default

production:
  <<: *default
```

`default: &default` and `<<: *default` are ordinary YAML for "every environment starts from these". Give an
environment its own values below the `<<:` line when it genuinely differs.

## 3. Rails' own settings

A site is a Rails application, and every Rails setting lives where Rails keeps it. The installer writes the few that
Nibble needs into those files, each under a `# Nibble:` comment that says why. They are yours to change like any
other line:

| File | What Nibble needs from it |
|---|---|
| `config/application.rb` | `config.time_zone`: the clock editors write in and scheduling runs on, such as `"Europe/London"`; UTC when unset |
| `config/environments/production.rb` | storage (S3 once `AWS_BUCKET_NAME` is set), and mail over SMTP for resets, invitations and notifications |
| `config/recurring.yml` | Nibble's jobs: scheduled publishing, update checks, snapshots and purges |
| `config/initializers/inertia_rails.rb` | how pages render, on the server through the SSR process |
| `config/initializers/webauthn.rb` | passkeys, allowed from the site's own URL |
| `config/initializers/content_security_policy.rb` | a baseline policy: no plugins, no framing by other sites, forms post only here |
| `config/routes.rb` | `/up`, which Kamal's proxy asks before sending traffic |

Nibble's links in emails use `url` from `config/nibble.yml`, whatever host the application's own mailers are given.
In production, a missing job or a passkey setting that no longer allows the site's URL is named at boot and by
`bin/rails nibble:check`.

## 4. Every key

| Key | What it does |
|---|---|
| `load_defaults` | the release whose behaviour the site uses, such as `"0.21.0"`; `"0.0"` when the line is missing. A release that changes something your site would notice ships it switched off, and raising this to that release's version switches it on. Upgrading never changes it — see [Upgrading](upgrading.md#9-raising-load_defaults) |
| `theme` | the active theme's handle, a directory under `site/themes/`, or one Nibble ships such as `crumbs` |
| `url` | the public site URL; canonical links, sitemaps, feeds and mail are built from it |
| `locales` | the site's languages: `code`, `default`, `url_prefix`, and `search_tokenizer` (`porter` or `trigram`); [forms](../modelling/form-translation.md) take text per locale |
| `reserved_paths` | paths content may never claim, on top of Nibble's own |
| `disable` | schema from Nibble or the theme to switch off, as `kind/handle` — `navigation/footer` |
| `sidebar` | how the Control Plane's sidebar groups your content — see [below](#9-the-sidebar) |
| `trash.retention_days` | how long trashed content is kept; 30 by default |
| `session.idle_minutes` | how long a Control Plane session lasts without activity before it ends; 120 by default |
| `assets.max_upload_mb` | the largest file anyone may upload |
| `assets.additional_extensions` | file types beyond the ones allowed by default |
| `assets.presets` | named image sizes — see below |
| `outbound.allowed_hosts` | the only hosts Nibble may call, for form deliveries, webhooks, API connections and tasks; CAPTCHA checks need no entry |
| `outbound.secrets` | the secret names those calls may use |
| `outbound.config` | plain values those calls may use, as `{config.name}` |
| `outbound.allow_private_networks` | `true` lets calls reach your own machine or a private network while developing; `false` by default |

`outbound.allow_private_networks` is for calling a CRM or API on your own machine or a private network while you
develop. It only takes effect in development and test; production ignores it, and `bin/rails nibble:check` reports an
error if it is set there. Everything else still applies: only http and https, `allowed_hosts`, and the host must resolve.

> [!NOTE]
> `reserved_paths` only adds. Nibble always reserves `/cp`, `/api`, `/mcp`, `/oauth`, `/forms`, `/media`, `/assets`,
> `/nibble-assets`, `/up`, `/sitemap.xml`, `/robots.txt` and `/.well-known`, because a site whose Control Plane was shadowed by a page could
> not be fixed from inside.

## 5. Image presets

A preset is a named size a theme asks for, so the size lives in one place rather than in every template. Four exist
out of the box:

| Preset | Size | Used for |
|---|---|---|
| `card` | 960 × 640, cropped | listings |
| `hero` | 1920 × 1080, cropped | wide banners |
| `content` | fits in 1440 × 1440 | images in the body; also the widths for images [written beside files](../modelling/content-as-files.md) |
| `og` | 1200 × 630, cropped | share images |

Add your own, or change one, in `config/nibble.yml`:

```yaml
assets:
  presets:
    logo:
      w: 400
      h: 200
      fit: contain
    card:
      w: 800
      h: 800
      fit: crop
      srcset: [400, 800]
```

`fit: crop` fills the size exactly, keeping the focal point in frame; `fit: contain` fits inside it. `srcset` lists
the smaller widths a browser may choose instead. An `assets` field names its preset with `preset: logo`.

A crop, rotation or flip made in the media library applies to every use of the image, with a preset or without
one: a field with no preset gets the edited image at its full edited size, in the format it was uploaded in, and
reports that size as its `width` and `height`. The untouched original is reached only from the Control Plane.

## 6. Environment and credentials

Secrets and per-machine addresses. In development they live in `.env`, which is never committed. In production they
are environment variables, set by the deploy, and the sensitive ones come from encrypted credentials.

Every variable Nibble or the files it writes into a site read, and what each does when it is not set:

| Variable | Default | Purpose |
|---|---|---|
| `SITE_URL` | `http://localhost:` and `PORT` | the public URL; in production it must be `https` and not localhost, or the site refuses to serve |
| `NIBBLE_THEME` | the theme in `config/nibble.yml`, then `crumbs` | the active theme |
| `NIBBLE_BLOCK_INDEXING` | unset | any value: disallow crawling, mark every page `noindex`, leave analytics off |
| `RAILS_MASTER_KEY` | the contents of `config/master.key` | unlocks the encrypted credentials; production will not boot without one or the other |
| `SMTP_ADDRESS` | `smtp.postmarkapp.com` | outgoing mail server |
| `SMTP_PORT` | `587` | outgoing mail port |
| `AWS_BUCKET_NAME` | unset | store uploads in this S3 bucket; unset, they are kept on the server's disk |
| `AWS_REGION` | `ap-southeast-2` | the region of the uploads bucket |
| `DB_SNAPSHOT_BUCKET` | unset | the S3 bucket for the nightly [backup](backups.md); unset, copies stay on the server and `nibble:check` warns |
| `DB_SNAPSHOT_REGION` | `ap-southeast-2` | the region of the backup bucket; a bucket anywhere else needs this set, or the upload fails |
| `INERTIA_SSR_PORT` | `13714` | the port server-side rendering listens on, if 13714 clashes |
| `PORT` | `3100` | the port Puma listens on; `bin/dev` takes the next free one when 3100 is in use |
| `VITE_RUBY_PORT` | `port` in `config/vite.json` | the port the Vite development server listens on; `bin/dev` moves it along with `PORT` |
| `WEB_CONCURRENCY` | one process | how many Puma worker processes to start; `auto` starts one per processor |
| `RAILS_MAX_THREADS` | `3` for Puma, `5` for the database pool when unset | threads per Puma process, and the database connections to match |
| `PIDFILE` | unset | where Puma writes its process id |
| `SOLID_QUEUE_IN_PUMA` | unset | any value: run the job worker inside Puma, as [Deploying](deploying.md) does |
| `JOB_CONCURRENCY` | `1` | how many job worker processes to start |
| `RAILS_LOG_LEVEL` | `info` | the production log level |
| `KAMAL_VERSION` | set by Kamal on each deploy | part of the [page cache](deploying.md#6-the-page-cache-and-cdns) key, so a deploy never serves pages the last release rendered |
| `NIBBLE_SECRET_<NAME>` | unset | a secret named in `outbound.secrets` |
| `NIBBLE_VERSION` | the latest release | read by the install script: the release to install |
| `NIBBLE_ARCHIVE` | unset | a local release archive, with its `SHA256SUMS` beside it, for `nibble:upgrade` to take instead of downloading one |
| `NIBBLE_REPOSITORY` | Nibble's own releases | the `owner/name` of a GitHub repository `nibble:upgrade` downloads releases from |
| `NIBBLE_OFFLINE` | unset | `1`: `bin/install` and `bin/upgrade` install gems and packages from the local cache only |
| `RAILS_ENV`, `RACK_ENV` | `development` | the environment `nibble:upgrade` runs its steps in |
| `BUNDLE_GEMFILE` | the site's `Gemfile` | set by `bin/kamal`, `bin/vite` and `config/boot.rb` when unset |
| `CI` | unset | any value: the test environment loads all code up front and `bin/brakeman` insists on its latest rules |
| `NIBBLE_DEV_TOOLS` | unset | set by the developer-tool commands (`nibble:dev:mcp`, `nibble:dev:tool`) for their own process |
| `NIBBLE_TEST_REPORT`, `RUBYOPT` | unset | used by the developer tools when they run the tests for an agent; not for you to set |

| Credential | Purpose |
|---|---|
| `smtp.username`, `smtp.password` | the mail server's login |
| `aws.access_key_id`, `aws.secret_access_key` | uploads, and the nightly backup |
| `nibble.secrets.<name>` | a secret named in `outbound.secrets`, if not in the environment |

Edit credentials with:

```sh
bin/rails credentials:edit
```

The installer created `config/credentials.yml.enc`, which is committed, and `config/master.key`, which is not.

> [!CAUTION]
> Credentials are encrypted with `config/master.key`, which is **not** in git. Lose it and the credentials cannot be
> read, and production will not boot. Keep a copy somewhere safe, such as a password manager.

## 7. In the Control Plane

Some settings are nobody's business but the people using the site, and asking for a deploy to change them would be
absurd:

- **Site settings → Integrations** — CAPTCHA keys, who mail comes from, analytics IDs, code for the page's head and body.
- **Site settings → SEO** — the title template and the defaults for search results and share cards.
- **Updates** — whether Nibble checks for new releases.

They take effect as soon as they are saved.

## 8. Checked before the site serves

In production, a wrong setting **stops the boot and names every problem at once**, rather than failing later on
some unlucky request: a missing or non-`https` `SITE_URL`, credentials that will not decrypt, S3 storage without its
bucket, region or access key ID, a theme that is named but absent.

Two more are reported as warnings, and the site starts anyway: no mail login, so password resets and notifications
will not send; and no `DB_SNAPSHOT_BUCKET`, so backups stay on the server.

A console and a migration still start, on purpose — otherwise a broken setting could not be fixed on the machine it
is broken on.

```sh
bin/rails nibble:check
```

prints the same report whenever you ask. Run it before you deploy.

## 9. The sidebar

The Control Plane lists every collection and taxonomy, the Library and Assets under **Content**. Once a site has collections that only
feed parts of pages, or lists nobody opens daily, group them so editors meet what they work on first:

```yaml
sidebar:
  sections:
    - title: Content
      items: [collections.pages, collections.posts, taxonomies.topics, assets]
    - title: Marketing
      items: [collections.testimonials]
  hidden: [collections.step_lists]
```

- The sections take the place of **Content**, in the order you write them, and so do the items in each. **Structure**,
  **Tools** and **Users** stay as they are.
- `library` is the [Library](../modelling/blueprints.md#42-shared-blocks), when the site has shared blocks.
- Anything you don't name goes at the end of the first section, so a new collection is never lost.
- `hidden` takes an item out of the sidebar. It is not a permission: search, links and its address still open it. To
  keep people out, change their [role](users-and-roles.md).
- A person sees only what their role allows, and a section with nothing for them isn't drawn.

`bin/rails nibble:check` reports a name that doesn't exist or is listed twice.
