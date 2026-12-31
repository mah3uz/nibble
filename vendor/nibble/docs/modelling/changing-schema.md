---
id: modelling-changing-schema
title: Changing the schema
description: Add, rename and remove fields and collections once content exists — what nibble:check refuses, and
  how content migrations move the data safely.
order: 11
---

# Changing the schema

Changing the shape of content that already exists is the one part of modelling to take slowly. This guide follows
Tidewater through the changes it made to its live site.

After reading this guide, you will know:

- Which schema changes are free, and which need care.
- What `nibble:check` refuses, and why a refused deploy never goes live.
- How to write, test and run a content migration.
- Every migration operation, and what each leaves alone.

## 1. The rule of thumb

**Adding a field is free. Renaming needs a migration. Removing needs a decision.**

| Change | What happens to existing content |
|---|---|
| add a field, a blueprint, a collection | nothing; the field is empty until someone fills it, even if it has a `default` — [`set_default`](#42-set_default) fills it |
| change a collection's or taxonomy's `route` | `nibble:prepare` moves every record to its new address, with a 301 from each live one |
| make a field required | existing entries are fine until next saved, when they must fill it |
| rename a field, a collection, a navigation or a global set | the old values are stranded under the old name — **migrate** |
| change a field's type | values stored as the old type may not fit — **check first** |
| remove a field, a set or a collection | the values are orphaned — **migrate them away, or accept losing them** |

## 2. What `nibble:check` protects

`nibble:check` compares the schema with the content stored under it, and refuses a change that would leave stored
content with no field to belong to:

```
✗ collections/posts: intro was removed and 14 records still hold it; add a migration in schema/migrations, or run nibble:check --allow-data-loss
nibble:check found 1 problem(s)
```

Only records that hold a value count: a field someone cleared holds nothing, so emptying a field everywhere is one
way to decide it can go.

It runs before every deploy, as part of `bin/rails nibble:prepare`. A deploy it refuses never becomes healthy, and
Kamal keeps the old release serving — a mistake here costs a failed deploy, not the site.

> [!CAUTION]
> `bin/rails nibble:check --allow-data-loss` turns those problems into warnings. Use it only when you have decided
> the data should go, because once the release is live, nothing will read it again.

## 3. A content migration

Say Tidewater's posts have a field called `intro`, and you decide it should be `summary`, to match the customer
stories. Renaming the field in the blueprint alone would strand every existing intro. A content migration moves
them.

### 3.1 Write it

```yaml
# site/schema/migrations/2026_10_01_rename_intro.yml
operations:
  - rename_field:
      collection: posts
      from: intro
      to: summary
```

A migration is a YAML file in a `migrations/` folder of the site's schema, `site/schema/migrations/`, run once, in file-name
order — so start the name with the date. Nibble reads the same folder in its own schema and in the active theme's
`schema/`, so a theme that renames a field can ship the migration that moves its content; the names of all three are
ordered together, and each is recorded under its layer, so two layers can use the same file name. Change the blueprint in
the same commit.

### 3.2 Try it

```sh
bin/rails nibble:content:migrate --dry-run
```

`--dry-run` runs every pending migration, prints what it changed, and rolls it all back.

### 3.3 Run it

```sh
bin/rails nibble:content:migrate
```

On a server there is nothing to run by hand: every deploy runs `bin/rails nibble:prepare`, which applies pending
database migrations, then pending content migrations, then `nibble:check`. Each migration is recorded, so it never
runs twice.

> [!IMPORTANT]
> Drafts waiting to be published are migrated too. Without that, publishing a draft written before the change would
> bring the old field back.

> [!NOTE]
> Migrations are idempotent: `rename_field` on content that has no `intro` left changes nothing. That is what makes
> a failed deploy safe to retry.

## 4. The operations

Each operation names a `collection` or a `taxonomy` to work on. `rename_field`, `set_default`, `set_value`,
`move_field` and `remove_field` also take a `global`, and change that global in every locale:

```yaml
- rename_field: { global: site, from: phone, to: telephone }
```

### 4.1 `rename_field`

```yaml
- rename_field: { collection: posts, from: intro, to: summary }
```

Moves each value from one field to another. `title` and `slug` cannot be renamed; they are not fields.

### 4.2 `set_default`

```yaml
- set_default: { collection: posts, field: reading_level, value: beginner }
```

Fills a field on every entry where it is empty, including entries where someone cleared it. Useful after adding a
field with a default, or a required one.

### 4.3 `change_blueprint`

```yaml
- change_blueprint: { collection: pages, from: page, to: landing }
```

Moves entries from one blueprint to another — when Tidewater split its pages into ordinary pages and landing
pages, for example.

### 4.4 `move_to_taxonomy`

```yaml
- move_to_taxonomy: { collection: posts, field: tags_text, taxonomy: topics, to: topics }
```

Turns free-text values into terms: each name becomes a term in the taxonomy — created if it does not exist — and the
entry points at it through the `to` field. The text field is removed.

### 4.5 `rename_collection`

```yaml
- rename_collection: { from: stories, to: customers }
```

Moves every entry to the collection's new handle. Rename the collection's file first: the operation refuses while
the old handle is still in the schema, or before the new one is. **URLs are left alone** — a rename is not a move.

Permissions move too. A role or a connected app that could edit `stories` can edit `customers`, approve its entries
if it could approve them before, and the collection keeps its row under **Agent access**. Permissions that name every
collection, such as `entries.*`, already cover the new handle and are left alone.

When the new handle already has entries — two collections merged into one — the old permissions are dropped instead,
because carried over they would reach the entries that were there first. The migration's report says so; tick what
each role should have under **Roles**.

### 4.6 `delete_collection`

```yaml
- delete_collection: { collection: webinars }
```

Deletes every entry of a collection that is no longer in the schema, with its drafts, revisions and
relationships, and takes the collection's permissions out of every role and connected app, so a collection given the
same handle later starts with nobody holding them.

> [!CAUTION]
> `delete_collection` removes entries outright — there is no trash to restore them from, because there is no
> schema left to restore them under. Take a [backup](../running/backups.md) first, and read the dry run.

### 4.7 `move_field`

```yaml
- move_field:
    from: { global: site, field: google_rating }
    to: { global: social, field: rating }
```

Moves each value to another field and removes it from the first: from one global to another, locale by locale, or
between two fields of the same collection, taxonomy or global. A locale with no `social` values yet gets them.

The field it moves to must be in the schema, and of the same type as the field it moves from — read from the
schema, or from the [last snapshot](#5-changing-a-fields-type) once that field has gone.

A record whose destination already holds a different value is left as it is, and named in the migration's report:

```
move site.google_rating to social.rating, leaving global 3 (fr) where rating already holds a value: 1
```

Its value stays where it was, so `nibble:check` keeps refusing until you decide. To replace what is there, add a
migration with `overwrite: true`:

```yaml
- move_field:
    from: { global: site, field: google_rating }
    to: { global: social, field: rating }
    overwrite: true
```

### 4.8 `remove_field`

```yaml
- remove_field: { collection: posts, field: intro }
```

Removes a field's stored values once it is no longer in the schema, so `nibble:check` passes without
`--allow-data-loss`. It refuses while the field is still in the schema.

Each record it changes gets a revision, and the one before still holds the value. A draft's value goes too, and a
draft has no revisions.

### 4.9 `rename_navigation` and `rename_global`

```yaml
- rename_navigation: { from: footer, to: site_footer }
- rename_global: { from: contact, to: company }
```

Moves a menu, or a global set, to its new handle in every locale. Rename its file first: each refuses while the old
handle is still in the schema, or before the new one is. The records keep their ids, so their revisions and drafts
come with them, and so do the permissions of roles and connected apps: whoever could edit `footer` can edit
`site_footer`.

A locale where the new handle already has a menu or values is left as it is, under the old handle, and named in the
report:

```
rename navigation footer to site_footer, leaving fr where site_footer already has one: 1
```

The permissions are dropped rather than carried in that case, as for a merged collection.

### 4.10 `delete_navigation` and `delete_global`

```yaml
- delete_navigation: { navigation: footer }
- delete_global: { global: contact }
```

Deletes a menu, or a global set, that is no longer in the schema, in every locale, with its drafts, revisions and
relationships, and takes its permissions out of every role and connected app. Each refuses while the handle is still
in the schema. Like `delete_collection`, there is no trash to restore from.

### 4.11 `set_value`

```yaml
- set_value:
    global: site
    field: apply_url
    from: /list-your-business
    to: /business
```

Changes a value the site already holds, on every record and in every locale where it still equals `from`. A record
where an editor has since put something else is left as it is, and so is one where the field is empty — unless `from`
is `null`, which fills the empty ones as `set_default` does. Values are compared as the field stores them, so
`from: "4"` matches a stored `4` in a number field.

For the rows of a grid or a replicator, `where` picks the rows and `to` names the keys to write in each:

```yaml
- set_value:
    global: site
    field: utility_links
    where: { link: /list-your-business }
    to: { link: /business, label: Business }
```

A row matches when each key in `where` equals its value. Only the keys in `to` change; the row keeps its id and
everything else. In a replicator, `where` can name the set as `type`, and a block whose set has no field for a key in
`to` is left alone.

`to` must be a value the Control Plane would accept: the migration is refused when it fails the field's own type and
validation — a link that isn't safe, a number past its `max`, an option the field doesn't offer, a required value left
empty. Rules that compare it with the record's other fields can't be judged without a record, so they aren't checked.
`title`, `slug` and the other columns, and secret fields, can't be set.

A pending draft changes too, but only while it still holds `from`; a draft where an editor has already changed the
value keeps theirs. Each record it changes gets a revision, and the one before holds the old value. The report names
each record and locale it changed, in a dry run too:

```
set site.apply_url in global 3 (en), global 4 (fr): 2
```

Use `set_default` to fill a field wherever it is empty. Use `set_value` to replace a value that was shipped — by a
theme, a package or an earlier release of the site — when editors may have changed it since. A
[package re-import](../running/content-packages.md#4-importing) with `--mode=update` replaces whole records with the
package's version, editors' changes included; `set_value` changes one value and leaves the rest of each record alone.

### 4.12 `move_to_library`

```yaml
- move_to_library:
    collection: call_outs      # the entries that are really blocks
    field: call_out            # the field in the set that points at one
    set: cta                   # the set, which has library: true
    map: { title: heading, summary: text, note: false }
```

Turns a collection made only to be pointed at into [shared blocks](blueprints.md#42-shared-blocks). Each `cta` block
whose `call_out` points at one published entry becomes a shared block with that entry's content, named after it, and
every page that pointed at it now shares it. The block keeps its place on the page, its id, whether it is switched on
and the fields in the set's `own`.

`map` says which field of the set each field of the entry fills. A field with the same handle needs no line, and
`false` drops one; an entry with a value that has nowhere to go stops the migration rather than losing it. An entry's
value wins over what the block held in the same field, even when it is blank, except in `own` fields, where the page's
stays. Pages that show
one entry with different settings around it get a shared block each, so no page changes what it shows.

Blocks that point at nothing, at several entries or at one that isn't published are left as they are, and the report
names their pages. Drafts change too. Run it while the set still has `field`; in a later release, take the field out of
the set and delete the collection with [`delete_collection`](#46-delete_collection).

### 4.13 `rename_taxonomy` and `delete_taxonomy`

```yaml
- rename_taxonomy: { from: tags, to: topics }
- delete_taxonomy: { taxonomy: regions }
```

`rename_taxonomy` moves every term to the taxonomy's new handle. Rename its file first, and the handle in each
collection's `taxonomies`. Entries keep their terms, and roles, connected apps and **Agent access** keep their
permissions. A term whose slug the new taxonomy already has stops the migration, which names it.

`delete_taxonomy` deletes the terms of a taxonomy that is no longer in the schema, and takes its permissions out of every
role and connected app. While something still uses one of its terms it refuses and says how many do; `force: true`
deletes them anyway. There is no trash to restore from.

A blueprint field that chose from the taxonomy is separate: change its `taxonomies`, or remove it with
[`remove_field`](#48-remove_field).

### 4.14 `share_identical`

```yaml
- share_identical: { set: testimonials, collection: pages, name: Customer stories }
```

Turns a block that is written out the same on several pages into one [shared block](blueprints.md#42-shared-blocks) that
they all show. The set needs `library: true`. No page looks different: each keeps its place, whether it is switched on and
the set's `own` fields.

| Argument | Means |
|---|---|
| `set` | the set whose copies to share |
| `collection` | look only there; without it, in every entry, term and global set |
| `field` | look only in this field of each blueprint |
| `name` | what to call the shared block in the library |
| `name_from` | the text field to name it after, such as `heading` |

Without either, a block is named after its first words, leaving out tokens such as `{phone}`. Copies that differ get a
shared block each; when two would have the same name, the second also says which page it came from:
`Customer stories (Home)`. Each language has its own. A block used once stays as it is, unless the library already holds the
same one. Blocks inside other blocks and rich text are found too, and drafts change with what is live. A copy that isn't
valid any more, such as one missing a field that is now required, is left alone and named in the report.

## 5. Changing a field's type

Nibble records the type of every field it has served. When a field's type changes — `text` to `integer`, say —
`nibble:check` reports the stored values that may no longer fit, before a deploy rather than after it. Record the
current types as the new baseline once you are happy:

```sh
bin/rails nibble:schema:snapshot
```

`nibble:prepare` takes the same snapshot automatically after every successful deploy.

## 6. A checklist for risky changes

1. Change the schema and write the migration in one commit.
2. `bin/rails nibble:content:migrate --dry-run` against a copy of production's data.
3. `bin/rails nibble:check` — no problems, and no `--allow-data-loss`.
4. Make sure last night's [backup](../running/backups.md) exists.
5. Deploy. If anything refuses, the old release keeps serving and the log says why.
