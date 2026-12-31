---
id: editing-publishing
title: Save, preview and publish
description: Saving is not publishing — drafts, live preview, publishing, scheduling, review, revisions,
  unpublishing and what to do if a save goes wrong.
order: 2
---

# Save, preview and publish

The most important idea in the Control Plane: **saving is not publishing.** This guide follows your post
announcing payment reminders from first draft to the site, and back.

After reading this guide, you will know:

- What saving does to a new entry and to a live one.
- How to preview a draft exactly as the site will show it.
- How to publish now, or schedule for later.
- How review works when a site turns it on.
- How to go back to an earlier version, and how to take something off the site.
- What visitors see, and when.

## 1. Drafts

A new entry is a draft until it is published: nobody outside the Control Plane can see it. **Save draft** keeps your
work; do it as often as you like.

An entry that is already live works the same way. **Save changes** stores your edits as a **draft of the live
entry** — the site keeps showing the published version until you publish the draft. That is what makes it safe to
rework a landing page over several days, hand it to a colleague for a look, or change your mind.

**Discard changes** throws the draft away and goes back to what is live.

## 2. Previewing

**Live Preview** shows the draft exactly as the site will render it — the real theme, the real layout — with a
**Preview** ribbon in the corner so nobody mistakes it for the live page. It updates in place as you type, where you
were reading. Use it before publishing, rather than publishing to see what
something looks like.

## 3. Publishing

**Publish** — or **Publish changes**, for a live entry — puts it on the site. From that moment visitors see it, the
sitemap lists it, site search finds it and, for the blog, the feed carries it.

An entry with no publish date takes the moment you publish it.

**Publish changes** asks for a short message about what changed, which the entry's history keeps beside the revision.
It is optional. To stop being asked, open the arrow beside the button and choose **Publish straight away**; the
choice is remembered for you alone, and **Ask for a message** brings the question back.

### 3.1 Scheduling

Give an entry a **publish date** in the future, in the column on the right, and publishing schedules it instead: the
button reads **Schedule**. A job runs every minute and publishes whatever has come due, so nobody needs to be at a
desk when it happens.

Tidewater announces features at 9am on Tuesdays. You write the post the week before, set the date, and schedule
it.

Collections that allow it also have an **unpublish date** — for an offer or an event that ends. Their list shows when
each entry **Starts** and **Ends**, and one whose end has passed reads **Ended**.

Times are on your own clock, and the field names it, as in "Europe/London time". When the site runs on another clock, its
time is shown beside yours. An unpublish date picked from the calendar means the start of that day, so set the time too if
the entry should stay up through it.

> [!NOTE]
> A scheduled entry shows as **Scheduled** in the listing and on the dashboard. **Publish now** on a scheduled entry
> ignores the date and publishes at once.

## 4. Review

Some collections require review: whoever wrote an entry cannot publish it themselves.

1. The author chooses **Submit for review**. The entry shows as **In review**.
2. Someone whose role may approve opens it, previews it, and chooses **Approve**, or **Send back** to return it to
   draft for another round.
3. Once approved, it is published — by the approver, or by anyone whose role may publish.

Each step is recorded in the entry's history. If a collection does not use review, you will never see these buttons.

> [!NOTE]
> Your developer turns review on for a collection. Tidewater's blog has it, since a second writer joined. See
> [Collections](../modelling/collections.md#6-publishing-drafts-and-revisions).

## 5. Revisions

Every publish keeps a **revision**. **History**, at the top of the editor, lists them: who published what, and when.

**Restore** on any revision makes a **new draft** from it rather than changing the live page, so you can look at it,
change your mind, and publish or discard it. Going back is never itself a risky act.

## 6. Unpublishing

**Unpublish** takes an entry off the site and keeps everything about it. It is not deletion: nothing is thrown away,
and it can be published again at any time. A visitor who follows an old link finds a missing page, which is
counted — see [Fix search results, share cards and broken links](redirects-and-seo.md).

> [!WARNING]
> When a menu or another page uses it, Nibble names those places first: they stop showing it until you publish it again.
> Links written inside text aren't always known, so give an address under **Send visitors to another page** when there is
> a good place to go. The redirect goes away by itself once the page is published again.

An unpublish date does the same with nobody watching, so the date field says how many places use the entry.

## 7. What visitors see, and when

Publishing updates the site immediately. Pages are cached for speed, and publishing clears exactly the pages that
used what changed — the post itself, the blog listing, the home page if the post appears there, the feed. You never
have to think about the cache, and you should never have to wait for it.

## 8. If a save goes wrong

If your connection drops or the browser closes before a save, Nibble keeps your unsaved work in that browser. Open
the entry again and a banner says "Unsaved changes from" a date and time "were kept in this browser". Choose
**Restore** to put them back in the form, or **Discard** to drop them. If the page was saved by someone else since, the
banner warns you that restoring puts your older changes back over theirs.

When an entry has a draft saved by you or a colleague, a banner at the top tells you who made it and when. It offers
**Preview**, **Discard** and **Publish changes**. If the live version changed after the draft was started, the banner
says so, and **View history** shows what changed.
