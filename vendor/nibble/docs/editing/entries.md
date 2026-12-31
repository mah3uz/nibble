---
id: editing-entries
title: Write and organise pages and posts
description: Find, write and organise pages and posts — the listing, the editor, blocks, URLs, nesting and deleting.
order: 1
---

# Write and organise pages and posts

An entry is one piece of content: a landing page, a blog post, a customer story. A collection is a group of entries of
the same kind, such as Pages or Blog. This guide follows you writing
Tidewater's announcement of payment reminders.

After reading this guide, you will know:

- How to find entries, and make the listing show what you need.
- How to write one, and what the editor's tabs hold.
- Where an entry's URL comes from, and what happens when it changes.
- How pages are nested and ordered.
- How deleting and restoring work.
- How to change words on many pages at once.

## 1. The listing

Open a collection in the sidebar — **Blog** — and its entries are listed.

![The blog's listing](../../images/cp/blog-listing.png)

- **Search** narrows the list by title as you type.
- **Filters** narrow it by status, kind of page, language, author or topic. **Save view** keeps a combination you use
  often as a tab beside **All** and **Drafts**.
- The **columns** button, on the right, chooses which fields are shown. Your choice is remembered.
- The **download** button beside it exports the list as a CSV file, and the **upload** button beside that imports one.
- Click a column heading to sort by it.
- Columns for fields such as a number, a date or a choice sort too, and fields that offer a filter (a choice, a yes/no
  switch or a date) add it under **Filters**: tick the options you want, pick yes or no, or give a from and to date.
  Entries with nothing in a sorted column stay at the bottom. Which fields offer these is the site's choice.

Tick entries to act on several at once: publish, unpublish, move, add a topic or move to the trash.

**Edit a field** gives them all the same value for one field, such as a category or a **Featured** switch. It replaces what
each one had. If you may publish, live entries change on the site at once, and any draft of theirs stays a draft; otherwise,
and where changes are reviewed, the change waits in a draft. Page blocks, long formatted text and search settings are
different on every page, so they aren't offered.

> [!NOTE]
> What you see is what you may do. If your role cannot publish, there is no Publish button — not a button that
> tells you off when you press it.

Structured collections, such as **Pages**, also have a **tree** view, and dated ones, such as **Blog**, a **calendar**.
Switch between them with the buttons at the top right.

### Import a spreadsheet

The **upload** button above a list takes a CSV file: two hundred locations, a price list, a team. It works for categories
and tags too.

1. Choose the file. Its first row must be headings.
2. Match each column to a field. Columns named like a field are matched for you; set the rest to **Don't import**.
3. Choose the column that says which entry a row is, such as **ID** or **Title**. A row that matches nothing is added.
4. **Check the file** shows what would be added, changed or refused, and why. Nothing is saved yet.
5. **Import** does it in the background.

New entries are drafts, and a live entry's changes wait in its draft, so you choose when they show. Only cells that differ
from the entry are saved, and an empty cell clears its field. To change many entries at once, export the list, edit it in a
spreadsheet and import it back: the **ID** column finds each entry even when its title changed.

Write dates as `2026-12-31`, switches as `Yes` or `No`, and choices, categories and related entries by name, separated by
commas. Pictures, page blocks and grids don't fit in a cell and aren't imported. A long text the export shortened, which ends
in `...`, can't be edited in the file. A file holds up to 5,000 rows.

## 2. Writing an entry

Choose the button at the top right — **New blog** here; its label is made from the collection's title — and the
editor opens:

![A page open in the editor](../../images/cp/page-editor.png)

The fields come from the kind of page you chose. Whoever built the site decides which fields each kind has.
Tidewater's posts have:

| Where | Holds |
|---|---|
| **Content** tab | the title, an excerpt and the body |
| **SEO** tab | how the post looks in search results and when shared — see [Fix search results, share cards and broken links](redirects-and-seo.md) |
| the column on the right | the slug, the publish date, the author, topics, featured image and template — and the parent page in a structured collection |

On a narrow screen the right-hand column folds into a tab of its own, called **Details**.

Below it, **Notes** is for the team: leave one, and `@mention` someone to tell them. Notes never reach the site.

Fields with a red asterisk (*) are required. The form tells you what is missing when you save, rather than failing
silently. Some fields are only required in some cases, depending on what you filled in elsewhere on the page. The asterisk
appears on them when they become required, and goes when they don't.

Some fields worth knowing by name:

| Field | What to expect |
|---|---|
| **Rich text** | a full editor: headings, lists, links, images, tables, code and find-and-replace |
| **Markdown** | plain text with simple symbols for headings and bold (Markdown), with a Preview button that shows exactly what the site will render |
| **Assets** | opens the media library, so you choose an image rather than upload another copy |
| **Entries**, or a label list such as **Topics** | a picker for other entries or labels — an author, a topic, related posts. To make a new label, see [Add and edit categories and tags](categories-and-tags.md) |
| **Page blocks** | build a page from blocks in any order: text, quote, call to action, image, gallery, pricing |

### Picking and creating related items

A field that points at other entries or labels shows a dropdown when there are only a few to choose from, and a search
box when there are many. Under it, **Create a new …** adds one without leaving the entry; it only appears if your role
lets you create that kind of item. A new entry opens in a panel at the side: fill it in, save it, and it is chosen for
you, as a draft until you publish it. A new label asks for its title and is live at once.

To change an item you have chosen, press the pencil beside it. It opens in the same panel, with its own **Save** and
**Publish** buttons. Saving there doesn't save the page underneath, and the page keeps everything you have typed.

### See where something is used

An entry or label that other content points at says so above its form: **Used in 12 places**. Choose it to see them.
Look before you change something shared, because the change appears in all of them. In a list, turn on the **Used by**
column to sort by it, which also finds what nothing uses.

### Working with blocks

A block is one building piece of a page: a quote, an image, a pricing table. Use the add button under the blocks
to add one, and fill it in. Where blocks have pictures, the two buttons at the top of the menu switch between pictures
and a list.

- **Move a block.** Open the **⋯** menu on the block and choose **Move up** or **Move down**.
- **Copy a block.** Choose **Copy block** in the same menu. You see "Block copied".
- **Paste a block.** Open another entry, or another place on the page. The add button then offers **Paste**. It only
  appears when that field has the same kind of block. The pasted block is a separate copy, so changing it
  does not change the first.
- **Share a block.** Keep one block in the library and show it on many pages. See
  [Share a block between pages](shared-blocks.md).
- **Undo a removal.** Choose the bin on a block to remove it. For a few seconds the message "Block removed" offers
  **Undo**. Removing a row of a table field, such as opening hours, works the same way ("Row removed"). After the
  message goes, the block is gone unless you [restore an earlier version](publishing.md#5-revisions).

> [!IMPORTANT]
> **Saving does not publish.** Save as often as you like; the site does not change until you publish. See
> [Save, preview and publish](publishing.md) — it is the one thing most worth understanding on your first day.

### Duplicate an entry

**Duplicate**, beside **Trash** in the editor and in a row's menu in the listing, makes a copy to start from. The copy is a
new draft in the same collection and language, titled "Title (copy)", with its own address. It is not published and
has no history or schedule, and you land on it straight away.

Fields are copied as they are, including blocks and rows, and the same images and linked entries. Read-only fields, and
fields set not to be copied, start empty or at their default. A field whose value must be different in every entry,
such as a unique code, is not copied. Duplicate appears only if you can create entries in the collection, and never for
a collection kept in the site's files.

## 3. URLs

An entry's address comes from two things: the pattern its collection uses — Tidewater's blog addresses look like
`/blog/introducing-payment-reminders` — and the entry's **slug**, the readable part. The slug is filled in from the title as you type, and you can change it in the
column on the right.

**Change the slug of an entry that is already live, and Nibble records a redirect from the old address to the new one.**
Links you have shared, other sites linking to you and search results all keep working. You can see the redirect
under **Redirects**.

> [!TIP]
> Title your post "Introducing payment reminders" and the slug comes out as
> `introducing-payment-reminders`. Shorter slugs read better in a shared link — `payment-reminders` — and it is
> cheapest to change one before the post is first published.

## 4. Nesting and ordering pages

In a structured collection — **Pages** — entries sit under one another. Use the tree view to drag a page under
another, or choose its **Parent** in the column on the right. The URL follows the structure, so moving `/integrations`
under `/features` makes it `/features/integrations`, with a redirect recorded from the old address.

Some flat lists, such as a team or a set of services, can be put in order too. Switch to the **Order** view, then drag an
entry by its handle, or open its menu to move it up, down, to the top or to the bottom. The site shows the new order at once.
In the list, tick several entries and choose **Move to top** or **Move to bottom**.

The page whose slug is `home`, at the top level, is the site's home page.

## 5. Deleting and restoring

**Trash**, at the top right of the editor, moves the entry to the trash. It leaves the site at once, and waits in
**Tools → Trash**, where it can be restored — URL and all — until the trash is emptied, 30 days later unless the site
says otherwise.

See [Restore something you deleted](trash.md) for restoring it, or deleting it for good.

A page with pages under it cannot be trashed until they are moved or trashed first.

> [!WARNING]
> If a menu or another page uses what you are trashing or unpublishing, one entry or several, Nibble names those places and
> asks you to confirm. They stop showing it until it is back. You can also send its visitors to another page.

## 6. Find and replace

When a product is renamed or a job title changes, **Tools → Find and replace** changes the words everywhere at once.

1. Type what to find and what to put in its place. Leave the second box empty to remove the words. **Match case** and **Whole
   words** narrow the search, and **In** limits it to some kinds of content.
2. **Find** lists every match in its sentence. Untick any you want to leave, one at a time or a whole page.
3. **Replace** changes the ones still ticked, in the background.

Each page is saved once, by its own rules. If you may publish it, a live page changes at once and any draft of it stays a
draft; otherwise, and where changes are reviewed, the change waits in a draft. A passage somebody edits after your search is
left alone, and the result says so.

It changes words in titles, text, blocks, search settings, shared blocks and site settings. It never changes links, web and
email addresses, slugs or anything you may not edit. Menus aren't searched.

**Links, not words** does the opposite: it finds links to one address and points them somewhere else, and leaves words alone.
Type a page's address, such as `/old-page`, and every link to it is found, whether it was written with your site's name, with
a slash at the end or to a section of that page. The new link keeps the section. An address on another site is found only as
you type it.

**Undo all**, on the result, puts back what the run changed, except a field somebody has edited since. Your last runs are listed
under **Find and replace**, and are kept for 90 days.
