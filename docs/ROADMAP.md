# Where Tuppence is heading

## The first milestone

It's done when you can ask Claude on your phone "what's safe to spend?", get a made-up answer from your own server, and nobody else can.

- [x] **Foundations:** the app, its database, settings and security policy
- [x] **Hello, Tuppence:** a remote MCP server, with one tool, `safe_to_spend`, that answers with demo data
- [x] **Online:** hosting it yourself, with HTTPS and encrypted backups
- [x] **Sign-in:** passkeys, for one owner
- [x] **Locking the remote MCP server:** OAuth, so only the apps you connect can use it

## Version 1

Everything needed to look after a month's money, on a server of your own.

- [x] **Getting your data back:** a backup has been restored by following [the guide](BACKUPS.md)
- [x] **AI apps can change a plan:** the last big thing missing from planning
- [x] **The quieter pages:** such as Transfers and AI apps, as friendly as the rest, and easy to use on a small phone
- [x] **Releases:** version numbers, and notes that say what's new and what to do when updating

## Next

- [ ] **Hosting, from the beginning:** follow [the guide](SELF_HOSTING.md) on a new server, and fix whatever isn't clear
- [ ] **A whole month, payday to payday:** ending with a new plan. It's been rehearsed with made-up money: what you'd spent before payday stays kept back without using up the new plan, late bills move into it, and Tuppence asks about one-offs that weren't paid

Everything else below can come later.

## After the first milestone

### Real money

- [x] **Ledger:** accounts, each in its own currency, and money in and out added by hand. It's double-entry underneath, inspired by GnuCash
- [x] **Categories:** a few to start with, and your own, shared by all your accounts
- [x] **Refunds:** they come off what you've spent, and don't count as income
- [x] **Your bank, when you ask:** payments fetched through Enable Banking, without making duplicates
- [x] **Your bank, by itself:** new payments fetched every night, and a nudge when a bank needs approving again
- [x] **All your banks at once:** one button on the home page and the Accounts page fetches from every connected account
- [x] **AI apps can read it:** your categories, and your payments a shop at a time, without account numbers or people's names
- [x] **Transfers:** both ends of moving money between your own accounts are found and joined up, so it doesn't count as spending or income
- [x] **Your own rules:** such as "anything from this shop is Groceries". They sort old payments and new ones, but never change one you've sorted yourself. One rule can sort money both ways, such as when friends pay each other back
- [x] **AI apps can help sort:** they try out, add, change and remove rules, with a separate permission, a preview, a history and a way to undo it
- [x] **Money to and from accounts I can't see:** you say that some payments are transfers even though only one side is here, such as savings at a bank that can't be connected, or someone paying their share into a joint account. They don't count as spending or income
- [x] **Rules for a type of shop:** such as "any restaurant or bar is Eating out", for banks that say what type of shop a payment was to. A rule with the shop's name in it still wins
- [x] **Sorting by hand:** every payment without a category in one list, whichever month it's from, so you can sort one-offs without making a rule
- [x] **AI apps can find a payment:** by name, amount, date, category or account, with a link to where you can change it
- [x] **AI apps can see trends:** what changed, bills with a new price, and each month beside the others, the same as on the Trends page
- [x] **AI apps can sort single payments:** they suggest where one-offs go, show you first, and put them there, with a permission of its own, a history and undo
- [x] **AI apps can find transfers:** they go through what looks like a transfer with you, including ones Tuppence isn't sure enough to ask about, and can sort payments to accounts it can't see, with the same preview, history and undo
- [x] **A page for each shop:** list everyone you've paid, by how often or how much, find one by name, and see every payment to it, from all your accounts, with refunds
- [x] **Charts for each shop:** what you've spent there over time, month by month, with each currency kept apart
- [x] **Search:** find any payment, shop, category or account by its name, or a payment by its amount
- [x] **Where the money goes:** a chart of each month's spending by category, with each currency kept apart
- [x] **Balances over time:** a line for each account, day by day, for the last three months
- [x] **Categories over time:** a chart of each category, month by month, with each currency kept apart
- [x] **Charts and trends:** this month beside a usual one, what goes to each category compared with what's usual, bills with a new price, and money in and out month by month
- [x] **New prices, sooner:** a bill that has always cost the same is pointed out the first time it's different, and once more when it's sure to be a new price
- [x] **A plan until payday:** what you expect to pay from each account, filled in from what you usually pay, with room for savings and surprises. You see what's left as you change things, with each currency side by side, and get a reminder of what you paid this time last year
- [x] **Plans that tick themselves off:** regular payments are ticked off when they arrive, everyday spending comes off its category, and anything unplanned comes off what you kept for the unexpected. Each side of a transfer is ticked off by itself
- [x] **A summary of your plan:** what the money is for, what's left, and what's still to come. Changing the plan has its own page
- [x] **A plan at a glance:** Tuppence walks to payday past a flag for each bill, with what's left for everyday spending, what's next to pay and what has gone to savings
- [x] **A nudge on payday:** the home page and the plan say when it's time for the next plan, and Tuppence asks what you've just paid for before you make it
- [x] **Low balance warnings:** Tuppence looks ahead day by day, and says if an account runs out before payday, even when the plan fits. You hear by which day it needs more money, and how much
- [x] **Missed bills:** the home page and AI apps say when a regular payment hasn't come, whether or not it's in your plan
- [x] **Bills ahead:** every quarterly and yearly bill for the year to come, with what they cost altogether. The home page mentions the big ones about six weeks before they're due
- [x] **Your own names for payments:** call a vague "PAYPAL PAYMENT" what it really was. Your name is in brackets after the bank's, and Tuppence uses both to find regular payments and bills ahead
- [x] **AI apps can name payments:** yours can ask "Is this payment for Dropbox?" and name it once you say yes. It has a permission of its own, a history and undo
- [x] **AI apps can see bills ahead:** ask yours which big bills are coming up, or to help you plan a bucket for them. It knows how much to put aside each month, and how much to start with, and only brings up saving if you do
- [x] **Buckets:** money that builds up for something, such as a holiday, and stays there past payday. One can have money in several accounts and currencies. Each plan puts in what you chose, and it's never spare until you take it out to use it
- [x] **Goals for buckets:** choose how much you'd like to have in one, and watch it fill up
- [x] **AI apps can look after buckets:** tell yours what you'd like to save up for, and it works out how much to put aside each payday and where there's room. It has a permission of its own, a history and undo
- [x] **Expected payments:** what you've spent, or are about to, comes off your plan before your bank says so, and is ticked off when it arrives. You can tell your AI app "I just spent about this much here, and it's a present"
- [x] **A real "safe to spend":** ask your AI app, and it says what your plan leaves you, for each account in it and altogether in each currency
- [x] **AI apps can start a plan:** when there isn't one, they offer to make it, with a separate permission
- [x] **Adding an account to a plan:** without starting again, with a look at what Tuppence would fill in there first. You can remove one again too
- [x] **AI apps can change a plan:** such as adding something you've just thought of, with a permission of its own, a history and undo
- [x] **Files from NatWest:** Enable Banking doesn't offer UK banks to free applications, so you download your payments and bring in the file. Overlapping files don't make duplicates, and the balances show if anything is missing. The home page reminds you when it's time for another
- [x] **Transfers that change currency:** money sent abroad, such as through Wise, is joined up even though a different amount arrives, and you see what it cost
- [x] **Accounts in the sidebar:** all your accounts are listed there whenever you're under Accounts
- [x] **Favourite accounts:** choose the ones you use most, so they come first and are on the home page
- [x] **On your home screen:** add Tuppence to your phone or computer like an app, with an icon of its own
- [x] **A page for when you're offline:** Tuppence says so, and goes back to where you were once you're connected again. None of your money is kept on your device for it
- [x] **A home page that says what matters:** your favourite accounts, how the plan is going, how full your buckets are, anything that needs you, how this month compares, and your latest payments
- [x] **A front page:** what visitors see at your address, with pictures of made-up money and how to get their own Tuppence
- [x] **Settings for what you see:** AI features and the numbers in the menu can each be turned off, and your main currency comes first
- [x] **Personality:** your AI app is cheeky by default. Choose gentle or strict instead, write a style of your own, or turn it off. No jokes about serious problems, such as a bill you can't cover
- [x] **Monzo:** through its own way in, with every pot as an account of its own. It asks for approval again every 90 days

The rest isn't built yet. It's here so that early decisions don't get in its way.

### Fairly soon: say it in a chat

An AI app is often the nearest way to Tuppence, so whatever you'd want to tell it, you can say there.

- [x] **Notes:** a few words on a payment, such as a nice meal out. They're under it in your lists, and you can find a payment by its note
- [x] **Notes on expected payments:** write one while you're still at the table, and it's copied to the real payment when that arrives
- [x] **AI apps can write notes:** tell yours about your evening, and it writes it down, all in one go or a bit at a time. It can find a payment by its note, too. It has a permission of its own, with the same history and undo, and AI apps can't see your notes unless you let them
- [x] **What you'd like AI apps to know about you:** tell Tuppence once that Biscuit is your rabbit, and every AI app you let see it knows, so you can write your notes just for yourself. You write it, or an AI app suggests a line and you say yes, with the same history and undo
- [ ] **AI apps can add cash purchases:** with the same history and undo
- [ ] **AI apps can manage categories:** adding and renaming them, with the same history and undo
- [ ] **An amount to stay above:** choose one for a bucket or an account, in Tuppence or through your AI app, and Tuppence warns you when it has less than that

### Later on

- [ ] **Guessing categories:** from how you've sorted earlier payments, and marked as guesses. Your own rules always come first, and if there's nothing to go on, Tuppence asks
- [ ] **Goals for accounts:** an amount to reach for the whole balance of an account, and how far along it is. Buckets have them already
- [ ] **Presents:** person, date and budget, worked backwards into a weekly amount
- [ ] **Photos:** on a payment beside its note, once AI apps can send one straight from a chat. Where it was taken is removed from it, and AI apps can't see your photos unless you let them
- [ ] **More UK banks:** files are the backup plan for those that can't be connected
- [ ] **A combined view in charts:** in your main currency, if you want one. They show each currency separately now
- [ ] **Last of all:** notifications, a demo mode that loads invented data, and possibly an API

## What stays the same

- **Tuppence never moves real money.** Bank access is read-only, and each self-hoster brings their own keys.
- **AI apps are kept in check.** Every change they make is logged and can be undone. They can never connect or disconnect a bank, and never get account numbers.
- **Tuppence never uses a language model to sort your payments.** AI apps can, if you let them.
- **It works for a cup of tea and for a house deposit,** and on a phone.
