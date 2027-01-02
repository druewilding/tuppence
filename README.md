# Tuppence

> A personal money tracker that you host yourself and can chat to through Claude and other AI apps.

![Tuppence on a computer and a phone, with a plan until payday, and a chat that asks “Can I buy more yarn?” and gets the answer “Yes, you have €8.38 left for crafts”](app/assets/images/welcome/social.jpg)

Tuppence is a Rails web app that keeps track of your spending, bills and savings. It has its own remote [MCP](https://modelcontextprotocol.io) server, so you can ask Claude, or another AI app that supports MCP, "what's safe to spend?" from your phone and get an answer from your own server.

You can connect your bank, or add your accounts and keep a list of money in and out by hand. Make a plan until payday, and your AI app can ask what's safe to spend. Only you can open its website, and only AI apps you've let in can ask it anything. [The releases](https://github.com/druewilding/tuppence/releases) say what's new, and [the roadmap](docs/ROADMAP.md) says what's coming.

## Try it on your own computer

You'll need the Ruby version in [`.ruby-version`](.ruby-version).

```sh
git clone https://github.com/druewilding/tuppence
cd tuppence
bin/setup
bin/rails server
```

Then open [http://localhost:3000](http://localhost:3000). Tuppence asks for a setup code, which shows that you're the one running it. Make one in another terminal:

```sh
bin/rails tuppence:setup_code
```

Use `localhost` rather than `127.0.0.1`, as passkeys need a name. If port 3000 is taken, start it with `PORT=4000 bin/rails server` rather than `-p 4000`, so that Tuppence knows its own address.

### Or with Docker

This runs Tuppence as it would run on a server:

```sh
docker build -t tuppence .
docker run -d -p 3000:3000 -v tuppence_storage:/rails/storage \
  -e SECRET_KEY_BASE=$(openssl rand -hex 64) --name tuppence tuppence
```

Get your setup code with `docker exec tuppence bin/rails tuppence:setup_code`.

To use another port, give it to both Docker and Tuppence, as Tuppence needs to know its own address: `-p 4000:4000 -e PORT=4000`.

Your database is in the `tuppence_storage` volume, so it's still there when you replace the container.

## Signing in

Tuppence has one owner, who signs in with a [passkey](https://fidoalliance.org/passkeys/): your device checks your fingerprint, face or PIN, and there's no password to remember or steal. The first person with a setup code becomes the owner. After that, nobody else can sign up.

The Security page is where you:

- **add more passkeys**, such as one for your phone and one for your computer
- **make recovery codes**, which each get you back in once if you lose your passkeys. Do this straight away
- **see where you're signed in**, and sign out anywhere else

Everyone else sees a front page, which says what Tuppence is and how to get their own. It never says anything about you or your money.

If you lose your passkeys and your recovery codes, make a new code on the computer Tuppence runs on:

```sh
bin/rails tuppence:recovery_code
```

A passkey only works at the address it was made for, so if you change `TUPPENCE_HOST`, you'll need a recovery code to add a new one.

## Keeping count of your money

Add each account on the Accounts page, with its currency, the day to start counting from and how much was in it. Then add **money out**, **money in** or **money moved** between your own accounts, which isn't spending. Amounts work however you type them: `1,234.50` or `1.234,50`.

Each currency is kept apart, and nothing is ever converted. If you move money between currencies, you say how much left and how much arrived.

Give what you spend and receive a **category**, such as 🛒 Groceries or 💼 Salary. You start with a few, and can add your own, change their names and emoji, or remove them on the Categories page. All your accounts share them. Each month shows where your money went, and each category lists what's in it. If you remove one, its payments stay and become uncategorised.

**Rules** sort payments for you, such as "anything from Example Supermarket is Groceries". You can see what a rule fits before you add it, and limit it to some amounts. Rules sort old payments and new ones, but never change one you've sorted yourself. If two fit, the one with the longest words wins. For a short name, a rule can go by whole words only, so that “bar” doesn't fit Barber. A rule for money out can sort money in too, such as refunds, or friends paying you back: it comes off what you've spent in that category. A rule can also be for a **type of shop**, such as "any restaurant, café or bar is Eating out", if your bank says what type a card payment was to. A rule with the shop's own name always wins over that. Remove a rule, and what it sorted becomes uncategorised again, unless another rule fits.

For one-offs that aren't worth a rule, the **To sort** page lists every payment without a category, from all your months and accounts. One side of a transfer isn't there, as it's waiting on the Transfers page for the other side. Choose a category there and the payment leaves the list, and your rules never change it.

**Shops** lists everyone you've paid, by how often or how much, and you can find one by name. If you've given payments a name of your own, they have a page with that name instead, so what you pay through PayPal doesn't have to be all in one place. Each has a page with a chart of what you've spent there each month, and every payment from all your accounts.

**Trends** says what's different lately: this month's spending day by day beside what's usual, the categories that went up or down last month, bills with a new price, and charts of money in and out and of each category. What's usual is the middle of the six months before, so something you only pay once a year doesn't count. The home page shows this month so far, once there are enough months to compare it with, and a bill with a new price for the first two weeks. If a bill has cost the same at least three times in a row, you hear about it the first time it's different. That may only be something extra, so Tuppence isn't sure until you've paid the new price twice.

The home page also says if a **regular payment hasn't come** when it should have, such as a direct debit that failed, or something you've really managed to cancel. It waits until the payment is clearly late and Tuppence has newer payments from that account, and stops mentioning it after about two weeks. A payment in your plan that's late is there too. AI apps can tell you about missed payments as well, apart from any with a name that's hidden from them.

**Bills ahead** lists the quarterly and yearly bills that are easy to forget, for the year to come, with what they cost altogether and each month, and a chart of which months have the most. Tuppence has to see something quarterly three times, or something yearly twice, to be sure of it. Something big that you only paid once, about a year ago, is listed as a maybe if it's in a category with regular bills in it, and doesn't count in the total. The home page mentions big ones from six weeks before they're due, unless they're in your plan or you've told Tuppence to expect them. If you'd like to put money aside for them, your AI app can help you plan a bucket.

To **find a payment** from any month, type part of its name, its amount or your note at the top of the Money page. It finds shops, categories and accounts too.

You can write a **note** on any payment, such as who was there for a nice meal out. It shows under the payment in your lists. If you write it on a payment you're expecting, it's copied to the real one when that arrives. AI apps only see your notes if you let them.

Banks can be vague, so you can give a payment **a name of your own**. Open it and type one, and "PAYPAL PAYMENT" becomes "PAYPAL PAYMENT (Dropbox)". What your bank said always stays. Give each of the payments for the same bill the same name, and Tuppence can see that it's a regular one, and list it under Bills ahead. When the next one comes, it's recognised if it costs almost the same, and otherwise once you've named it too. AI apps only see your names if you let them, apart from any that are in your plan.

For a **refund**, add money in and choose what you'd bought, such as Shopping. It comes off what you've spent in the month it arrives, and doesn't count as income.

When you stop using an account, close it: it's put away, but its history stays. You can also delete one along with everything in it. Transfers to your other accounts then become money in or out, so those balances don't change.

Underneath is a double-entry ledger, so every amount that leaves one place has to arrive in another. Tuppence only keeps count: it never moves real money.

### Seeing where it goes

The **Accounts** page has a small line beside each account, showing how its balance has gone up and down over the last three months. Each has its own scale, which always includes zero, so compare their shapes rather than their heights. Choose an account to see a bigger one, with its highest and lowest days. Point at it to see what was there on any day. A line turns red below zero.

The **Categories** page has a chart for each month of what went to each category, in one currency at a time. Choose the month and the currency at the top. The list beside it has every amount and its share, and choosing a category shows its payments. Refunds come off what you spent.

A category's own page shows it **month by month** for a year, with the average and the month with the most. Months that aren't whole, such as this one, are left out of the average. Choose a month to see its payments.

### Planning until payday

The **Plan** page helps you decide what to do with your money when you've just been paid. Choose which accounts to plan with and when your next payday is, and Tuppence fills in what it expects:

- **Regular payments,** weekly, monthly, quarterly or yearly, that are due by payday. It finds them in what you've paid before, and leaves out any that have stopped.
- **Moving money** to your other accounts, even in another currency. You type how much leaves and how much arrives, so you can compare what it costs.
- **Everyday spending,** such as groceries, at about what you usually spend. A plan for several months has several months of it.
- **Putting aside:** savings, something for the unexpected, and a buffer. Your next plan for that account starts with the same amounts.
- **Buckets:** what you've chosen to put in each one every month.

Change anything until it fits. What's spare in each account changes as you type, with each currency side by side. Put a minus in front of money that's coming in, such as from your savings.

As your payments come in, the plan keeps up:

- Regular payments and transfers are ticked off. Each side of a transfer has its own tick, since it can take days to arrive.
- Savings are ticked off once you've moved the whole amount to a savings account, all at once or a bit at a time.
- Everyday spending comes off what you planned for its category, once it's sorted.
- Anything you didn't plan comes off what you kept for the unexpected, and so does everyday spending that goes over.

Opening a plan shows Tuppence on their way to payday, with a flag for each day something is paid, and what's left for everyday spending, what's next to pay and what has gone to savings. Below that is how it's going in each account: a chart of what the money is for, what's spare, how much of your everyday spending you've used, and what's still to pay or arrive. Choose **Change the plan** to move things around, or to add another account. You see what Tuppence would fill in there before anything is saved, and the rest of your plan stays as it is. You can remove an account again too.

A plan that fits can still run out on the way, if a bill is due before the money for it arrives. So Tuppence looks ahead day by day, and the plan and the home page **warn you** if an account needs more money by a certain day. Only what has a day counts, so everyday spending comes on top. Money on its way without a day doesn't count until it arrives.

Open any line to see which payments it counted. You can also tick things off yourself.

It also asks **"Have you thought of these?"**, with quarterly and yearly payments due soon after payday, and the biggest things you paid around this time last year.

**On payday**, the home page and your plan say that it's time for the next one. Wait until your pay is here, and tell Tuppence about anything you've just paid for, so that it doesn't come off the new plan when it arrives.

A plan never changes your payments or balances.

### Buckets

A plan only lasts until payday. A **bucket** is for money that builds up over several, such as for a holiday or presents. It's a label on money you already have, so nothing moves at your bank.

- **Each new plan puts in** the amount you chose for each month, and you can change it there. You can also put money in or take it out at any time, or move it between buckets.
- **What's in a bucket stays there** after payday, and isn't spare or safe to spend.
- **When you want to use some, take it out.** Then it's spare again, and you spend it as usual.
- **It can have a goal,** such as what the holiday costs, and you see it fill up. Only money in the goal's own currency counts. Your buckets are on the home page too.
- **It can have money in several accounts,** with a total for each currency.

Tuppence says so if an account has less in it than its buckets say.

### From your bank

Tuppence can **fetch payments from your bank**, in most of Europe, and from Monzo in the UK. You approve it at your bank, choose which accounts to bring in, and press one button whenever you want the latest from all of them. It can only look. It uses your own free account at [Enable Banking](https://enablebanking.com), or Monzo's own way in, and [Connecting your bank](docs/BANKS.md) goes through it.

If you move money between two accounts that are both connected, one bank says it left and the other says it arrived. The **Transfers** page finds those pairs and asks you about each kind once. Say yes, and Tuppence joins them up, along with new ones as they arrive, so they don't count as spending or income. That works for money that changes currency too, once it has happened a few times. You can undo it.

Sometimes only one side is there, such as savings at a bank that can't be connected, or someone paying their share into a joint account. On the same page, **add an account I can't see**, give it a name, and make a rule for the payments to and from it. They no longer count as spending or income, and you can see how much has gone each way. AI apps don't see its name, or the words in its rules, unless you let them see everyone's names. They can add rules for it if you let them, but only you can add the account itself.

On your own computer, there's a pretend bank to try first.

### From a NatWest file

Monzo is the only UK bank that Tuppence can connect to, but it can also read the **CSV files you download from NatWest**. Choose Accounts, then Add an account, and give it a file. You see what's in it before anything is added, and Tuppence uses the balances to check that no payments are missing. Files can overlap and come in any order. [Files from NatWest](docs/BANKS.md#files-from-natwest) has the details. The home page reminds you when it's time for another file, and says which day to start from.

## Ask your AI app about it

MCP is an open standard for how AI apps, such as Claude, talk to other programs. Many MCP servers are local: the app starts them on your computer, and only that computer can use them. Tuppence is a **remote MCP server**: it has a web address, so once it's online you can use it from anywhere, including your phone, with your computer switched off.

It's at `/mcp`, and has these tools:

| Tool                        | What it does                                                                                            |
| --------------------------- | ------------------------------------------------------------------------------------------------------- |
| `list_categories`           | Lists your categories, with how many payments are in each and what they add up to                       |
| `summarise_payments`        | Gathers your payments by shop, with the most frequent first, so you can work out how to sort them       |
| `find_payments`             | Finds single payments, each with a link to where you can change it                                      |
| `show_trends`               | Says what changed lately, which bills have a new price or haven't come, and what came and went each month |
| `show_bills_ahead`          | Lists the quarterly and yearly bills that are coming up, and what it takes to put money aside for them  |
| `safe_to_spend`             | Says what your plan leaves you to spend until payday, from each account and altogether in each currency |
| `start_plan`                | Makes a plan until payday, when you don't have one that's still going                                   |
| `show_plan`                 | Lists what's in your plan, how much of it has been used and what's left                                 |
| `change_plan`               | Adds things to your plan, changes their amounts or takes them out                                       |
| `list_buckets`              | Lists your buckets, with what's in each, its goal and what goes in every month                          |
| `work_out_saving`           | Works out how much to put aside each payday for something you want later                                |
| `change_buckets`            | Adds and changes buckets, and moves money in, out and between them                                      |
| `list_expected_payments`    | Lists what you've spent that your bank hasn't said yet, and what has arrived lately                     |
| `add_expected_payments`     | Allows for something you've just spent, or are about to, until its payment arrives                      |
| `tick_off_expected_payment` | Says which payment an expected one turned out to be                                                     |
| `remove_expected_payments`  | Stops waiting for payments that aren't coming                                                           |
| `list_rules`                | Lists your rules for sorting payments                                                                   |
| `preview_rules`             | Shows what new rules or changes to your rules would do, without changing anything                       |
| `add_rules`                 | Adds rules, and sorts your payments with them                                                           |
| `change_rules`              | Changes rules, and sorts your payments again                                                            |
| `remove_rules`              | Removes rules                                                                                           |
| `preview_sorting`           | Shows what putting single payments in some categories would do, without changing anything               |
| `sort_payments`             | Puts single payments in your categories                                                                 |
| `list_transfers`            | Lists payments that look like transfers, what you've said about them, and accounts Tuppence can't see   |
| `preview_transfers`         | Shows which payments would be joined up as transfers, without changing anything                         |
| `answer_transfers`          | Says which payments are transfers, and joins them up                                                    |
| `name_payments`             | Gives payments your own names, beside what your bank calls them                                         |
| `write_notes`               | Writes what you tell it in the notes on payments, and on ones you're expecting                          |
| `change_about_owner`        | Adds to what you'd like AI apps to know about you, or takes something out                               |

The first six only read. **Finding payments** works by name, amount, date, category or account, so you can ask "is anything in the wrong category?" and open each payment your app suggests to change it yourself, or let your app do it. **Trends** are the same as on the Trends page, so you can ask "what's different about November?" or "which bills have gone up?". **Bills ahead** are the same as on that page, so you can ask "which months are the most expensive?". If you'd like to save up for them, ask for help with a bucket: Tuppence works out how much to put aside each month, and how much to start with so that an early bill doesn't empty it. You can start with less, and your app should only bring up saving if you do.

**What's safe to spend** comes from your plan until payday: what's in each account, without what still has to be paid, is for everyday spending, is put aside or is expected to leave. Money that's still on its way doesn't count until it arrives, but you also get what's left once it has. It's never less than zero: if nothing is spare yet, you hear whether the plan is only waiting for money, or really short. If an account runs out before payday, you hear by which day it needs more money. You also get what's left for each kind of everyday spending, such as eating out, and what that is per week until payday. You can ask about only one currency or some of your accounts, such as while you're abroad. Without a plan, you only get your balances.

The others each need a permission. They're all ticked when you connect an app, so untick any you don't want it to have. **`start_plan`** makes a plan when you don't have one that's still going, filled in from what you usually pay. Your app should check the accounts and the payday with you first. The Plan page says which app made it.

The ones for **changing your plan** are for whatever you think of after that, such as "I have to pay the dentist 800 kr before payday, so take it from eating out". Your app does what you ask straight away, and should check with you first if it has to choose something itself. It can see everything in the plan you're using, even if that's someone's name, but what your buckets are called and what goes in them is only for apps that may look after those. It can't delete the plan, change its payday or add an account. The plan's page lists what each app changed, with a button to undo it.

The ones for **buckets** help you save up. Tell your app "I want to go on holiday in July, and it'll cost about 12,000 kr". Tuppence counts the paydays until then, works out how much to put aside each time and says which accounts have room for it in your plan, so your app can suggest a bucket and ask where the money should come from. It can also set a goal or change it, change what goes in, move money between buckets and take it out when you've used it, but it can't remove one. It sees their names, even if one is someone's name. The Buckets page lists what each app did, with a button to undo it.

The ones for **expected payments** are for the days before your bank says what you've spent. Tell your app "I spent about 2,500 kr on dinner at Example Bistro last night", and that comes off your plan straight away. When the payment arrives, Tuppence ticks it off and puts it in the category you said. If it isn't sure, your app or you can say which payment it was. You can do all of this yourself on the Expected page too, and undo what an app did there.

The ones for **rules** have a permission of their own. Your plan, buckets, expected payments, rules, transfers, your own names for payments, your notes, what you'd like apps to know about you and which category a payment is in are all an app can ever change, and it can never move money. Rules leave alone the payments you've sorted yourself. With this permission it can also see the words in your rules, even if they're someone's name, apart from rules for accounts Tuppence can't see, and could work out names that Tuppence hides from which payments its rules sort. The Rules page lists what each app added, changed and removed, with a button to undo it.

The ones for **single payments** are for one-offs that aren't worth a rule. Ask "help me sort the payments that don't have a category", and your app shows you where each one would go before it does anything. It can move payments you've sorted yourself too, and the preview says which those are. The To sort page lists what each app sorted, with a button that puts it back.

The ones for **transfers** look for money moving between your own accounts. Your app sees what Tuppence would ask you about on the Transfers page, and can answer once you've seen which payments would be joined up. It can also try two payments that Tuppence isn't sure enough to ask about, such as money that has only changed currency once. With this permission, and the ones for rules or single payments, it can sort payments into the accounts Tuppence can't see. The Transfers page lists what each app said, with a button to undo it.

The one for **your own names** lets your app see what you've called your payments, whatever you've written there, and help you name more. It can ask "Is this payment for Dropbox?", and do the rest once you say yes. Give both of last year's and this year's payments the same name, and it can find the bill under Bills ahead too. To add names, it must also be allowed to see everyone's names, as it could otherwise work out the ones Tuppence hides by trying some. The Money page lists what each app named, with a button to undo it.

The one for **notes** is for telling your app about your day. Say "I've just had dinner at Example Bistro with a friend, about 480 kr, and the dessert was ridiculous", and it expects the payment with your note on it. Tell it more later, and it adds that. When the payment arrives, the note is copied to it, and you can ask "where was that dessert?" It sees all your notes, whoever is in them. The Money page lists the notes each app changed, with a button to undo it. One that came with a new expected payment isn't listed there, as you can change it or stop expecting that payment on the Expected page.

The one for **what you'd like AI apps to know about you** saves you from explaining the same things in every chat. Write it on the AI apps page, such as "Biscuit is my rabbit" or "I'm learning to play the piano", or tell your app to remember something. It can suggest a line too, and should wait for you to say yes. Every app with this permission gets all of it with every answer, so don't write anything there that you wouldn't tell the companies behind them. The AI apps page lists what each app changed, with a button to undo it.

**How your app talks to you** is up to you. Choose cheeky, gentle or strict on the AI apps page, write a style of your own, or choose none. It's cheeky to start with. Tuppence sends it with every answer, so a change works straight away, but it only asks: the app decides how well it follows it. A style never changes the amounts, and your app is told not to joke about serious problems.

What the tools answer becomes part of your chat, so the company behind your AI app sees it too. Tuppence **always hides account numbers**, along with anything that could be one. It also **hides who you've paid or been paid by, unless it looks like a business**, going by what your bank says. That can miss someone who takes cards under their own name. Some banks don't say enough to tell, so every name is hidden: if that hides too many shops, let that app see everyone's names, with the box when you connect it or Show names on the AI apps page. The names of your own categories and accounts are always shared, and so are those of the payments you're expecting, with any app that may look after them. An app that may look after your rules can't see the words of one for an account that Tuppence can't see, but if it tries to add a rule with exactly the same words, it can work out that there's one already.

### From your phone or the web

[Put Tuppence online](docs/SELF_HOSTING.md), then add `https://tuppence.example.com/mcp`, with your own address, to your AI app. In Claude, that's a custom connector on [claude.ai](https://claude.ai/customize/connectors). Your copy's "AI apps" page, at `/connect`, has your address ready to copy and goes through each step.

The first time, your app sends you to Tuppence. Sign in with your passkey, check which app is asking and where you'll be sent back to, and choose Allow. From then on it can ask by itself, but it can only change what you left ticked. To change your mind about that, disconnect it and connect it again. Whether it sees everyone's names is a box of its own, which isn't ticked to start with, and you can change that at any time on the AI apps page. The AI apps page shows what's connected, when each app was last used and which version of Tuppence it connected to, and disconnects any of them at once.

### On your own computer

You can try it before putting it online. With Tuppence running on your computer, connect an app that's on it too, such as [Claude Code](https://claude.com/claude-code):

```sh
claude mcp add --transport http tuppence http://localhost:3000/mcp
claude mcp login tuppence
```

The second command opens Tuppence in your browser, so you can allow it. Then start `claude` and ask "which shops do I pay most often?". To disconnect it, run `claude mcp logout tuppence`, then `claude mcp remove tuppence`.

### Which apps can connect

Tuppence only lets in the apps in its settings, which are Claude and Claude Code to start with. To let in another, set `TUPPENCE_ALLOWED_APPS`. That replaces the list, and cuts off any app you leave out, so keep the ones you use:

```sh
TUPPENCE_ALLOWED_APPS="https://claude.ai/oauth/mcp-oauth-client-metadata https://claude.ai/oauth/claude-code-client-metadata https://app.example.com/client.json"
```

The app has to:

- support remote MCP servers
- publish who it is in a [Client ID Metadata Document](https://datatracker.ietf.org/doc/draft-ietf-oauth-client-id-metadata-document/), whose address is what goes in the list

Apps that need to register themselves, or be given a client ID and secret, can't connect yet. Claude on the web, on computers and on phones, and Claude Code, have been tested so far.

For the curious: this is OAuth 2.1, as the [MCP specification](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization) describes it. An app gets a token that lasts an hour and only works at your `/mcp`, and swaps it for a new one each time it runs out. If a used one ever turns up again, someone may have copied it, so Tuppence disconnects the app and you connect it again. An app that asks nothing for 90 days is disconnected too.

## Settings

The cog beside Sign out has the settings for what you see. They're the same everywhere you sign in, and the first two are on to start with:

- **Show AI features.** Turn it off if you don't want anything to do with AI. The AI apps page and every tip about them go away, any connected app is disconnected, and no app can connect. If an app has changed something, such as your plan or rules, you can still see that and undo it there.
- **Show number labels.** Turn it off to hide how many payments are waiting, in the menu and on the home page.
- **Main currency.** Choose which one comes first, if your accounts have several. Trends opens with it too. It only changes the order: different currencies are never added together or converted.

The rest are for whoever runs the server, and are environment variables. [`.env.example`](.env.example) explains each one, and they all have a default except `SECRET_KEY_BASE`, which you need in production.

| Setting              | What it's for                               | Default     |
| -------------------- | ------------------------------------------- | ----------- |
| `TUPPENCE_HOST`      | The only address Tuppence, and its passkeys, work at | `localhost` |
| `TUPPENCE_TIME_ZONE` | When your days and months start             | `UTC`       |
| `TUPPENCE_ALLOWED_APPS` | The AI apps that may ask to connect      | Claude and Claude Code |
| `TUPPENCE_BACKUP_…`  | Where to send [backups](docs/BACKUPS.md), and the key that locks them | no backups |
| `TUPPENCE_ENABLE_BANKING_…` | Your Enable Banking application, for [fetching from your bank](docs/BANKS.md) | no banks |
| `TUPPENCE_MONZO_…`   | Your client at Monzo, for [fetching from it](docs/BANKS.md#monzo) | no Monzo |
| `SECRET_KEY_BASE`    | Signs cookies. Keep it secret               | none        |
| `RAILS_LOG_LEVEL`    | How much to write in the log, in production | `info`      |

To use a `.env` file with Docker, add `--env-file .env` in place of `-e SECRET_KEY_BASE=…`. Rails doesn't read the file by itself.

## Put it online

[Hosting your own Tuppence](docs/SELF_HOSTING.md) goes through it step by step: a small server, a domain, HTTPS and deploying with Kamal.

## Backups

Every night, Tuppence can copy its database to storage somewhere else, such as Amazon S3 or Backblaze B2. Each copy is encrypted first, with a key that only you can open. [Backups](docs/BACKUPS.md) explains how to turn them on, and how to get your data back.

## Development

```sh
bin/rails test           # tests
bin/rails test:system    # tests in a browser (needs Chrome)
bin/standardrb           # code style
bin/brakeman             # security checks
bin/update-klods         # get the latest klods CSS and JavaScript
bin/screenshots          # take the front page's pictures again (needs Chrome)
```

The backup tests need [age](https://github.com/FiloSottile/age) 1.4 or later, and are skipped without it.

Tests, examples and screenshots only ever use made-up money.

## What it's made with

- [Rails](https://rubyonrails.org), with [Hotwire](https://hotwired.dev) and no Node build step
- [SQLite](https://sqlite.org), so your data is one file that's easy to back up
- [age](https://github.com/FiloSottile/age), which encrypts the backups
- [klods](https://www.druewilding.com/klods/), for how it looks

## Licence

[MIT](LICENSE)
