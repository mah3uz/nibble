---
id: editing-site-settings
title: Change the site's settings
description: Change the site's name, logo, contact details, search defaults and tracking tools, and know that settings go live as soon as you save.
order: 7
---

# Change the site's settings

Some things belong to the whole site rather than to one page: its name, its logo, the contact email in the footer.
These are the site's settings. At Tidewater, the marketing team changes the tagline here when the pitch changes.

After reading this guide, you will know:

- Where the settings are, and what is in each group.
- How to change one.
- Why a saved change is live at once.

## 1. Open the settings

Choose **Site settings** in the sidebar, under **Structure**. You see a short list of groups. Open the one you want.

| Group | Holds |
|---|---|
| **Site** | the name, tagline, logo, favicon (the small icon in the browser tab), contact email and social links |
| **SEO** | how pages look in search results by default. See [Fix search results, share cards and broken links](redirects-and-seo.md) |
| **Integrations** | analytics tools and snippets of your own. See [Add analytics and custom code](analytics.md) |

Whoever built your site may have added more groups. You only see the groups your role allows.

## 2. Change a setting

1. Open the group, for example **Site**.
2. Change the field. A logo is chosen from the [asset library](assets.md), like any other image.
3. Choose **Save**.

To add a social link, choose **Add link**, then fill in its label and address.

## 3. Saving is live at once

> [!WARNING]
> Site settings have no drafts. The moment you save, the change is on the live site. Check the field before you save.

Pages you have not touched pick up the new setting too: change the tagline and every page that shows it changes.

### 3.1 Use a setting in your text

Some settings, such as a phone number or a price, can be put into text. Where a text field has a braces button (**Insert a site
setting**) beside its label, place the cursor where the words should go, choose the button, then the setting. Formatted text
shows it as a small box; a plain field shows a reference such as `{global.site.phone}`, with what visitors read underneath.

When the setting changes, every page that uses it changes too. The settings group lists those pages, so you can see what a
change touches. An entry's title can't hold one.

### 3.2 Put an earlier version back

**History**, at the top of a group, lists every save: when, who, and what each field was before and after. Find the one you
want and choose **Restore**. The site changes at once, and what you replaced stays in the history, so you can go back.
Passwords and keys are never shown there; you only see that one was set.

## 4. Screens that ask for your password

**Integrations** runs code on every live page. Nibble asks for your password again before it opens. Enter it and carry
on. The other groups open straight away.
