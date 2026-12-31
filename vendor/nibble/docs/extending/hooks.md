---
id: extending-hooks
title: Ruby hooks and events
description: Your own Ruby beside Nibble's — initializers, load hooks, event subscribers, form and task handlers,
  webhooks and gems.
order: 1
---

# Ruby hooks and events

Say you want two things Nibble does not do: tell the team's chat channel when a blog post goes live, and start a
trial account when someone books a demo. Both are a few lines of Ruby in the right place.

After reading this guide, you will know:

- Where your own Ruby lives, and when it runs.
- How to add behaviour to a record without reopening its class.
- How to react to content changing.
- How to give a form a handler.
- How to update a global or call an API from Ruby on a schedule.
- How to tell another application with a webhook.

## 1. Your own code

A site's `app/` loads beside Nibble's, exactly where a Rails application keeps it: `app/models`, `app/jobs`,
`app/mailers`, `app/controllers`. Nothing of Nibble's is in there, so nothing you add is ever in the way of an
upgrade.

Gems of your own go in `Gemfile`, below the line that reads Nibble's:

```ruby
# Gemfile
eval_gemfile "vendor/nibble/Gemfile"

gem "slack-notifier"
```

## 2. Initializers

`config/initializers/*.rb` run at boot. They are where the rest of this guide's code
goes.

```ruby
# config/initializers/slack.rb
Rails.application.config.after_initialize do
  TidewaterSlack.webhook_url = ENV["SLACK_WEBHOOK_URL"]
end
```

## 3. Load hooks

Add behaviour to Nibble's records as their classes load, rather than reopening them:

```ruby
# config/initializers/entries.rb
ActiveSupport.on_load(:nibble_entry) do
  def reading_minutes = values["body"].to_s.split.size / 230
end
```

`:nibble_entry`, `:nibble_term` and `:nibble_asset` are available.

> [!WARNING]
> Reopening a Nibble class — `class Nibble::Records::Entry` in your own file — works today and breaks quietly
> later, when the class changes under you. Load hooks are what exist to prevent that.

## 4. Events

Nibble publishes what happens to content, and a site can subscribe:

```ruby
# config/initializers/announce.rb
Nibble::Events.subscribe("record.published", async: true) do |name, payload|
  next unless payload["collection"] == "posts"

  AnnouncePostJob.perform_later(payload["id"])
end
```

| Event | When |
|---|---|
| `record.created`, `record.saved` | an entry, term, global or menu is created or saved |
| `record.published`, `record.scheduled`, `record.unpublished` | publishing |
| `record.trashed`, `record.restored`, `record.deleted`, `record.moved` | the trash, deleting for good, and the tree |
| `workflow.transitioned` | review moved an entry on |
| `form.submitted` | a form was submitted |

A pattern ending in `.*` — `record.*` — matches a family. The payload carries the record's `type`, `id` and `locale`,
its `collection` or `taxonomy`, and for entries its `uri`, `previous_uri` and whether it `was_live`, plus the `actor`
who did it.

> [!IMPORTANT]
> Pass `async: true`. An asynchronous subscriber runs after the change is committed, from an outbox: a slow or
> failing subscriber cannot hold up or undo the publish, and nothing is lost if the process dies in between. A
> synchronous one runs inside the publish itself, and an error in it stops the publish.

Keep subscribers short, and hand real work to a job, as above.

## 5. Form handlers

A form can name a handler that Ruby provides, for what a template cannot express:

```ruby
# config/initializers/forms.rb
Nibble::Forms.register_handler("start_trial", lambda do |form:, data:, submission:|
  TrialAccount.create_from_demo_request!(email: data["email"], team_size: data["team_size"])
end)
```

```yaml
# site/schema/forms/demo.yml
handler: start_trial
```

The handler runs in a background job after the submission is stored, so a slow handler never keeps the visitor
waiting. `nibble:check` refuses a form whose handler is not registered.

## 6. Task handlers

A [scheduled task](../modelling/scheduled-tasks.md) can name a handler, and the handler is the supported way for your
own Ruby to change a global or call an API connection. Say Tidewater wants the number of active carriers on its home
page, and the API only lists them:

```ruby
# config/initializers/tasks.rb
Nibble::Tasks.register_handler("carrier_count", lambda do |task|
  task.logger.info("carriers last counted at #{task.last_success_at || 'no time yet'}")
  carriers = task.connection(:tidewater).get("/carriers").json.fetch("carriers")
  task.update_global(:stats, { carriers: carriers.count { |carrier| carrier["active"] } })
  { carriers: carriers.size }
end)
```

```yaml
# site/schema/tasks/carriers.yml
title: Carrier count
schedule: at 6am every day
handler: carrier_count
```

The handler is given one argument, the task's context:

| Method | What it does |
|---|---|
| `update_global(handle, values, locale: nil)` | saves `values` over the global's stored ones, in the site's default locale unless you name another, through the same checks and history as an editor's save; raises `Nibble::Error` when they aren't valid |
| `connection(handle)` | the [API connection](../modelling/form-delivery.md#22-api-connections) of that name, with `get(path, **options)`, `post(path, body:, **options)` and `request(method, path, **options)`, each returning the response (`status`, `ok?`, `json`, `body`) |
| `last_success_at` | when the task's last successful run started, or `nil` |
| `task` | the task: `handle`, `title`, `schedule` |
| `logger` | the application's logger |

Calls through `connection` go through the same checks as every call Nibble makes — `outbound.allowed_hosts`, no
private addresses — and are logged with the run. A hash the handler returns is kept with the run; an error it
raises fails the run, and administrators hear about it. `nibble:check` refuses a task whose handler isn't
registered.

## 7. Webhooks

When the thing to tell is another application, you may not need Ruby at all. **Webhooks**, in the Control Plane,
posts a signed payload to a URL on the events you choose — the same events as above — and shows each delivery and
its retries. Setting one up, the events, the retry schedule and the delivery log are in
[Webhooks](../running/webhooks.md).

Each delivery is a JSON `POST` with an `X-Nibble-Signature` header, `t=<timestamp>,v1=<signature>`, where the
signature is the HMAC-SHA256 of `<timestamp>.<body>` with the webhook's secret. Check it before trusting the body.

You could, for example, rebuild the product's in-app "What's new" panel from a webhook on `record.published`.

> [!NOTE]
> Webhook URLs are subject to `outbound.allowed_hosts` in [configuration](../running/configuration.md#4-every-key),
> like every call Nibble makes.
