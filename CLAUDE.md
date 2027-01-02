# Tuppence

A personal money tracker: a Rails web app with a remote MCP server, so its owner can ask Claude, or another AI app, about their money from anywhere. It's public and MIT licensed, and other people host their own copies. [docs/ROADMAP.md](docs/ROADMAP.md) says what's built and what's coming.

## Ground rules

- **Never commit secrets, real financial data, or anyone's real address, server or deployment settings.** Tests, fixtures, demos and screenshots use invented data only, and examples use `tuppence.example.com`.
- **A migration must never make a table again while foreign keys are on,** as dropping the old one deletes or unlinks everything that points to it. Rails does that on SQLite for `add_foreign_key`, `add_reference` with a `foreign_key:`, `change_column` and `remove_column`, among others. Add a column with its `REFERENCES` in plain SQL, as `LetAiAppsSortPaymentsAndTransfers` does, or follow `LetAccountsBeUnseen`. Try it on a database that has something in it, and check what points to that table afterwards.
- **Nothing about one owner is hard-coded.** What a self-hoster may want to change is a setting: an environment variable, read in `config/tuppence.yml`, explained in `.env.example` and listed in the README. Change all three together. In code, use `Rails.configuration.x.tuppence`.
- **Money is whole minor units (øre, pence) with a currency code.** Never floats, and never add two currencies together.
- **Pages load nothing from other sites.** The content security policy (`config/initializers/content_security_policy.rb`) blocks it. Don't loosen it: copy the file into `vendor/` instead.
- **Tuppence uses they/them pronouns**, and says "I" in the app.
- Keep the README written for someone who has never seen the project. Text is in British English, in sentence case.

## Stack

- **Rails 8.1**, with Hotwire and importmap. No Node build step
- **SQLite**, in `storage/`, which is a persistent volume in production. `bin/docker-entrypoint` runs migrations when the server starts
- **klods-ruby**: its builders are available in every view, with no imports
- **HAML**: every view is `.html.haml`
- **Kamal** deploys it to one server (`config/deploy.yml`), reading everything private from `.env`. `config/cloud-init.yml` sets the server up, and [docs/SELF_HOSTING.md](docs/SELF_HOSTING.md) is the guide: keep them in step. `.kamal/hooks/post-deploy` trims Docker's build cache on the owner's computer, and must never make a deploy fail
- **StandardRB** for style, **Brakeman** for security
- **Solid Queue** runs things on a timer (`config/recurring.yml`), in production only. It runs inside the web server's process and has its own database
- No Redis. Use Solid Cache when something needs it

Action Mailer, Active Storage and Action Cable aren't loaded (`config/application.rb`). Turn one on only when it's needed.

## Ledger

Double entry: every `Movement` has `Entry` rows that add up to zero in each currency. A positive entry is money arriving in its account.

- **Only write to the ledger through `Movement#record`,** which is safe when two tabs or apps change the same movement. It checks that the entries cancel out. Entries are replaced, never changed.
- The owner's accounts and the ledger's own (spending, income, starting balances, currency exchange) share the `accounts` table. **Use `Current.user.accounts.money` for anything the owner sees.**
- Money changing currency passes through the exchange account, so no exchange rate is ever needed or guessed. `ExchangePrice` is what the owner really paid, worked out from both amounts. Its `ROUGH_WORTH` only rules out transfers that can't be right: never show it or convert with it.
- A balance is always added up from the entries, never stored.
- A closed account always has a balance of zero, and `Movement` refuses anything that would change that. Offer `accounts.money.active` wherever the owner chooses one.
- Deleting an account (`Account#remove`) turns its transfers into income or spending, so other balances stay the same.
- **Categories are ledger accounts** of kind spending or income, without a currency, so every account shares them. `accounts.categories` is the owner's own, and `accounts.any_category` includes the two uncategorised ones, which can't be renamed or removed. Removing a category (`Account#remove_category`) makes what's in it uncategorised. Show one with `category_label`, which adds its emoji. A change to `Account::BASIC_CATEGORIES` only reaches new owners, so existing ones need a migration.
- **A transfer between two connected accounts arrives as two movements.** `TransferFinder` pairs them, but only the owner says they're transfers: a `TransferRule` is their answer for one kind. `Movement#join` makes two into one and `Movement#split` undoes it, and neither changes a balance. If the money changed currency, a kind needs three pairs at a similar price before it's suggested, and `ExchangePattern` decides which payments belong together from its usual price and gap. A suggestion always shows exactly what accepting it would join. Never join anything the owner has sorted or changed.
- **A payment from a bank keeps the bank's words, and the owner can give it a name of their own,** which is then its `description`. Show `Movement#name`, which has both ("PAYPAL PAYMENT (Dropbox)"), never the description by itself. `PaymentName` is the same for what's read without loading movements, and says whether two names could be for the same thing: either one counts, unless the owner has named both. `RegularPayments` goes by the bank's words, and by the owner's name for what has no rhythm otherwise, so naming one payment never splits up a bill. A bill is only called that if most of its payments are, or the one just before the latest, for almost the same amount. If the bank says the same about other things too, a payment without the owner's name has to cost almost the same to count as that bill. So does one that the owner calls something else, and `PlanProgress` gives it to a line with that name first. Compare what the bank says with `PaymentName.same_kind?`, which leaves out dates and references, and shorten a name with `PaymentName#short`, which keeps the owner's at the end. What was planned before the owner named it still has the bank's words for a key, which `RegularPayments::Payment#planned_as?` allows for. AI apps only get the owner's names through `ToolAnswers#own_name` or `PayeeSummary`'s `own_name`, if they have `tuppence:names`, as those may say who the owner was with.
- **A payment's `note` is the owner's,** who can find it with `MoneySearch`. Apps only get it through `ToolAnswers#own_note` or `PayeeSummary`'s `own_note`, if they have `tuppence:notes`, and otherwise can't search notes or tell that there is one. A joined transfer has both payments' notes, and `Movement#split` gives each its own back, unless the owner has changed it since. An `ExpectedPayment` has one too, which `tick_off` adds to its payment and `untick` takes off again, in the same way. Leaving `note` out of `Movement#record` keeps it, and an empty one takes it away.
- **A `Shop` is anyone the owner has paid,** person or business, worked out from the payments' names by `PayeeSummary.key`. It's for the owner, so it shows every name: never use it for an AI app. Its address has the id of one of its payments, and the box that finds one works in the browser, so that no names reach the logs. Payments that the owner has named belong to a shop with that name, not to the bank's (`Payment#bank_key`), and the two link to each other. `summarise_payments`, for AI apps, still goes by the bank's words.
- **There can be ten years of payments, and every page has to stay quick.** Read many of them with `PaymentReader`, or `pluck`, as loading each movement with its entries takes about ten times as long. The menu is on every page, so be extra careful with what `to_sort_count` needs.
- **`MoneySearch` finds things for the owner,** from the Money page. It looks at everything the bank said, so never use it for an AI app: `PaymentSearch` is for those. What the owner types is sent with POST, to keep it out of addresses and logs. `Spelling` copes with letters that banks garble, for this and for rules, and `find_controller.js` does the same for a list that's already on the page.
- **A `CategoryRule` is the owner's own way to sort payments,** and `CategorySorter` works out afresh which rule each one belongs to, after every fetch and every change to a rule. `Movement#category_rule` says a rule chose the category. Never sort anything without one that has a category, or that's `kept_from_rules`: the owner decided that. What a rule sorted can still be joined into a transfer. One for money out can sort what comes back too (`money_in_too`), as a refund, and an income rule with the same words beats it. Rules from before that only go one way until the owner changes them. A rule has words or a `ShopType`, never both, so show it with `CategoryRule#title`. Rules keep the type's key, so changing one needs a migration.
- The To sort page lists `Current.to_sort` from every month, a page at a time. That's everything without a category but one side of a transfer (`TransferFinder#one_sided`), which waits on the Transfers page, and the same goes for `uncategorised_only` in the tools for AI apps. Its answers are Turbo Streams, so that the owner keeps their place, and the count in the menu (`to_sort_count`) changes with them.
- **An account that Tuppence can't see** (`accounts.unseen`) is on the ledger's side too, without a currency, and isn't one of `accounts.money` or `accounts.categories`. Payments are sorted into it like a category, by the owner or a `CategoryRule`, which then fits money both ways. They keep the kind spending or income, which only says the direction, so **work out totals from the accounts' kinds, never from the movements'**. `Account#sorted_into?` covers both. Its name may be a person's, so tools for AI apps go through `ToolAnswers#sorted_name`, and `RuleTools#shown_words` for its rules. An app needs `tuppence:transfers` to sort anything into one, by its id (`ToolAnswers#unseen_account`), and only the owner can add one.
- **A refund is a movement of kind income in a spending category** (`Movement#refund?`), so it lowers spending. A month's spending can be negative, so don't use `abs` on it.
- Transfers and starting balances aren't income or spending.
- **A `Plan` is what the owner expects until payday,** and never touches the ledger. `RegularPayments` finds what's paid at a steady rhythm, and `PlanSuggestions` fills in a new plan and points out what may be forgotten, including what the last plan had that nobody has seen paid (`left_over`), for as much as is still left of it (`PlanProgress#still_needed`). `PlanProgress` works out afresh which payments since then belong to which line, so only the owner's own ticks are saved. What's left is worked out twice, in `Plan#left` (with `PlanProgress::Done#still`) and in `plan_controller.js` as the owner types, so change both. Every button on the page saves the whole form, apart from lines that an AI app has changed since the page was opened (`seen`). When in doubt, be cautious: something due on payday counts as still to pay, and a bill that varies is the most it has cost lately, unless it's quarterly and goes with the seasons (`Regular#money_on`).
- **`PlanAhead` looks at a plan day by day,** and says when an account runs out before payday, which a plan that fits can still do. Only what has a day counts, and it's cautious: what's late is still to be paid, money that's late or has no day isn't coming, and payments leave before money arrives on the same day. A line that's paid several times follows its known rhythm, and otherwise a careful guess. Anything after payday is left out. An app that may not see expected payments never gets a day from one (`expected_days`). The plan, the home page and `SafeToSpend` all use it.
- **An account that joins a plan later** (`Plan#add_account`) only brings what leaves that account. Never change what the owner has already decided about the others. Transfers that were already going there are linked to it, so they arrive in it. Its payments from before the plan never count, whenever they came in, as its balance already has them, apart from money from another account in the plan, which has to count as arrived if it counts as sent. Any since then that count as new are left out of the history its lines come from, so that they have a line to come off. The preview saves what's typed and adds the account for real, then undoes it all (`Plan#try_out`), so it's always what the owner would get. Taking one out (`Plan#remove_account`) removes its own lines, but what the others send it still leaves them. Those lines keep `regular_key` and `arriving_minor_units`, so that they can be linked again, and never get a tick that the owner didn't give.
- **An `ExpectedPayment` is money the owner has spent, or is about to, that hasn't left yet.** It belongs to an account, not a plan, so it lasts past payday. `PlanProgress` counts it as if its payment were here, and `Plan#spare_balance` takes it off the balance, so nothing changes when the real one arrives. `ExpectedPaymentFinder` ticks it off after every fetch, but only when it's sure: letting go of money too early is worse than asking. A payment that was here first, or one of several that fit, needs the same day and almost the same amount. `Plan#expected_payments` and `SafeToSpend` leave out anything after payday, so change both. Ticking off puts the payment in the category the owner said, unless they've sorted it themselves. One from before a plan that was already there when the plan was made (`PlanProgress#kept_back_before?`) only comes off the balance, or ticks off a line of its own, and never uses up a category or the unexpected. Once it has arrived, `PlanProgress` still knows it by the owner's name for it and the day they gave (`Payment#told`), so it stays with the same line and plan.
- **A `Bucket` is a label on money in the owner's accounts,** which lasts past payday and never touches the ledger. `BucketMoney` adds up its `BucketEntry` rows. Nothing comes out by itself, whatever the owner pays for: they take it out, and then it's spare. It can have money in several accounts. If it has a goal, `BucketProgress` says how full it is, and only money in the goal's currency counts. Its picture (`buckets/_picture`) only has a level with a goal, so that one without never looks partly full. A `PlanLine` of kind `bucket` keeps one entry in step with itself, and the plan's other sums leave out what was in there before (`Plan#in_buckets`). Once a plan is over, its entries stay where they are, whatever happens to its lines. They also stay if it goes because its only account was deleted. Money for a bucket in an account outside the plan has an entry without a line.
- What's left of a whole account (`Plan#left`) is called "spare" on every page, as "left" is for one budget. A plan's own page is a summary that only reads, with one `PlanSummary` for each account and a `PlanWalk` for all of them at the top, and the form is on its edit page. Saving goes back to the summary, and every other button stays on the form.
- **Charts are klods' own builders,** such as `column_chart`, `line_chart`, `donut` and `bar`, so they work without JavaScript or inline styles. Give them minor units, with `chart_amounts` for the side and `Money#to_s` for the words. `Doughnut` only decides what the parts are. Each chart has one currency and calendar months, except in a plan and for balances (`BalanceHistory`, the last three months), and says every amount in words beside it. Their colours are klods' settings (`--klods-chart-1` and so on), set in `look.css`. Check any new ones for colour-blind people.
- **`Trends` compares one whole calendar month with what's usual,** which is the middle of the six before it, and never an average, as something paid once a year would count. `SpendingPace` does the same for the month that isn't over, day by day, and `PriceChange` finds bills with a new price among the `RegularPayments`. They say what changed, never whether it's good: more than usual isn't red. They show the owner every name, so `ShowTrendsTool` gets any name in its answer from `PayeeSummary` instead, and the page and the tool always say the same. The home page has the `SpendingPace`, and one `PriceChange` while it's `news?`.
- **`MissedBills` finds `RegularPayments` that haven't come,** for the home page. It would rather say nothing than be wrong, so it leaves out habits, days that Tuppence may have no payments for (a file is only known up to its last payment), anything paid since under a similar name from any account, what the owner has told Tuppence they've paid or ticked off in any plan, and what the current plan says itself (`Overview#late`). `ShowTrendsTool` has them too, with the plan's own once those are late, but never one whose name is hidden, or even that there is one: an app could guess the name by expecting a payment with it and seeing whether the missed one goes away. For the same reason, whatever an app added only counts by the name that the app asking may see (`MissedBills#name_for`).
- **`BillsAhead` lists the quarterly and yearly `RegularPayments` for a year,** as many of each as there are in one, so that they add up to what a year costs. What was only paid once is a maybe, which never counts in the total or reaches the home page. The home page has the big ones that are due within six weeks (`soon`), unless the plan has them or the owner expects them. It shows the owner every name, so `ShowBillsAheadTool` gets any name from `BillsAhead#shown_name` instead, and whatever an app added only counts by the name that the app asking may see (`name_for`), as with `MissedBills`. `BillsAhead#saving` works out what to put aside, which only AI apps show, and only when the owner asks: never nudge anyone to save for bills.
- **A button that asks before it does anything ends in "…",** in what it says and in its `aria-label`, and so does one that only opens a page about it, such as "Delete this account…". Anything that can't be undone has to ask, with `turbo_confirm`, or `confirm_controller.js` if its form is outside Turbo. Buttons that act straight away never have one.
- **Keep pages short on a phone.** For a list that can get long, use `shared/_first_few` as a layout, which folds away the rest. Every page in the menu has an icon (`SidebarHelper`, `LookHelper::ICONS`), and `test/system/phone_test.rb` checks that each page fits.
- **Write amounts with `Money#to_s`** ("£5.00", "5.00kr"), which `plan_controller.js` copies, or on buckets with `Money#to_short_s` ("300kr", but "300.50kr"), and **dates with `to_fs(:day)`** ("Wed 30 Dec 2026"). Months by themselves are "December 2026". Rates are "per": "€24.00 more per year", never "a year". How often something happens is still "once a year".
- `Money.parse` reads what people type, in English or Danish style. It returns nil rather than guess.
- Keep descriptions, names and amounts out of the logs.
- In tests, `LedgerHelpers` adds accounts and movements, and `assert_ledger_balances` checks the lot.

## Banks

`BankSource.for(connection)` is where payments come from: `EnableBanking`, `Monzo`, or `PretendBank` on your own computer until they're set up. `BankSource.in(country)` is for connecting a new one. [docs/BANKS.md](docs/BANKS.md) is the guide: keep it in step.

- **It only reads.** Never add anything that could move money.
- A `BankConnection` is one approval at one bank, and approving again makes a new one that takes over the old one's `BankAccount`s. They're recognised by `identification_hash`, since `uid` changes each time.
- `BankFetch` does the fetching, in `BankFetchJob`. Banks' references can be missing, repeated or changed, so **don't rely on them alone** to spot duplicates: `BankFetch#new_ones` explains how it's done.
- `NightlyFetchJob` runs every hour, and `BankAccount#due?` says whether it's time. Banks only allow a few fetches a day without the owner there, so never fetch more often by yourself. An account's first fetch is left to the owner, as it decides how much history there is.
- `BankTransaction` keeps what the bank said, exactly. A transfer that's been joined up has one for each end. It stays when its movement is deleted, so that the payment doesn't come back.
- Some payments only come with an account number. `BankPayment#description` never uses a full one as a name.
- **Monzo** is approved in two steps: `BankConnection#sign_in`, and `#finish` once the owner has said yes in its app. It refuses to list more than a year at once, so `Monzo#find` goes back a piece at a time. Its full history is only there for five minutes, so `BankHistoryJob` keeps it in `BankAccount#history` until they've chosen where it goes. If Monzo stops early (`Monzo#reached`), `BankAccount#missing_from` and `#missing_until` say which days didn't arrive, so that the owner hears about it and the next approval can fill them in. Payments have the day they were made and can take weeks to settle, so every fetch goes back 88 days. Some never settle, though Monzo has taken them off for good, so after 60 days they count as settled (`Monzo::SETTLED_AFTER`). That has to stay well under the 88, or a fetch would stop seeing them first. They can still change or be let go, so they're kept as `BankPayment#only_old?`, and `BankFetch#update_old_ones` changes or deletes their movements until Monzo says they've settled, but never an amount that the owner has changed. Its tokens are encrypted, and could move money in and out of pots, so **only ever send GET requests with them**, apart from logging out. A refresh token works once, so they're only renewed under a lock (`Monzo#renew`), which is in `storage/` because two containers share that during a deploy. Monzo doesn't list what's in a pot, so that comes from the account's own payments, turned around. Its balance already leaves out payments that haven't settled, so they're added back.
- **Files from NatWest** are for accounts that can't be connected. `NatwestFile` reads one and describes its payments as Enable Banking would, so `BankPayment` understands both. A `FileImport` waits until the owner has seen what's in it, and then `FileAdder` adds it in `FileImportJob`, a few payments at a time, so it has to be safe to run again after stopping halfway. It tells payments apart by the balance after each one, and `MissingPayments` finds gaps the same way. `BankFetch` and `FileAdder` share `AddsPayments`. Never keep an account's own number: `FileImport.fingerprint` recognises it. `NextFile` says when an account needs another one.
- Never log what a bank says, or show its own error messages. `BankSource::Error` only keeps the code.
- To see which details a bank fills in, use `tuppence:bank_report`. Never ask anyone for real payments.
- In tests, `BankHelpers` has an example bank, `MonzoHelpers` a pretend Monzo, and `NatwestHelpers` makes files. Nothing is sent over the internet.

## Remote MCP server

`/mcp` is for AI apps, not browsers. It's a remote MCP server: apps reach it over HTTP, on the owner's computer in development and over the internet once deployed. `app/mcp/mcp_endpoint.rb` sets it up with the official `mcp` gem and `config/routes.rb` serves it directly, without a controller. Tools are in `app/mcp/` too, and only turn answers into JSON: the sums belong in `app/models/`, where the website can use them.

- `safe_to_spend` gets its sums from the plan, through `SafeToSpend`. Money that's still on its way doesn't count until it arrives, so it can be less than `Plan#left`. It's never negative, and `plan_status` says why there's nothing spare, so that an app doesn't mistake waiting for money for being short. Without a plan it only gives balances: never guess. It leaves out what the owner has called the things in their plan, as those can be people's names.
- **Account numbers never reach an app.** Put any text from a bank or the owner through `HiddenNumbers.hide`.
- **Who the owner paid is hidden unless it looks like a business** (`BankPayment#nobody_private?`), or the owner lets that app see them (`ConnectedApp#sees_names`), on the consent page, where it's never ticked to start with, or later on the AI apps page. If in doubt, hide it, and never send a movement's description by itself. Category and account names are always shared, and the pages say so.
- **`find_payments` only searches the names that app may see** (`PaymentSearch`, through `PayeeSummary#payments`), or it could guess its way to a hidden one. Its note says that hidden ones can't be found whenever words are given, not only when some would have fitted.
- A tool finds who's asking with `ToolAnswers#connected_app`, and only reads through that app's `user`.
- Each request stands alone: no sessions and no open streams. Test new tools both ways that apps connect, as `test/integration/mcp_test.rb` does: with a handshake (up to 2025-11-25) and without (from 2026-07-28).
- MCP is an open standard, so any AI app may connect. Say "Claude" only for something specific to Claude, such as its settings page.
- **`start_plan` needs `tuppence:plans`,** and does nothing while there's a plan that lasts beyond today. `Plan#made_by` says which app made one. It answers as `safe_to_spend` does (`SafeToSpendAnswer`).
- **`show_plan` and `change_plan` need `tuppence:change_plans`,** which `PlanTools#planning_app` checks. Changes go through `PlanChange`, a batch at a time, all or nothing, and it keeps each line before and after so that the owner can undo it. Undoing leaves alone whatever has changed since, and remembers which parts it did, so that changes can be undone in any order. An app's line is the owner's once they change it (`Plan#revise`). Until then it's only ticked off by names that app may see (`PlanProgress#named?`), as with expected payments. An app can't rename a line, for the same reason.
- **The tools for buckets need `tuppence:buckets`,** which `BucketTools#bucket_app` checks. `BucketSaving` works out how to save up for something, so that an app never has to. Changes go through `BucketChange`, a batch at a time, all or nothing. The owner can only undo all of one, while what it did is still as it was. An app can't remove a bucket. Without this scope, the tools for the plan don't say what a bucket is called, and refuse to change what goes in one.
- **The tools for expected payments need `tuppence:expected`,** which `ExpectedPaymentTools#expecting_app` checks. An app could guess who the owner paid by expecting a payment to them, so one that an app added is only ticked off by itself if that app may see the payment's name, and as if it couldn't once it's disconnected. `safe_to_spend` only mentions them to an app with that permission. Removing one only marks it, so that the owner can undo it.
- **The tools for rules need `tuppence:rules`,** which `RuleTools#rules_app` checks. An app without it still sees them, so that it can explain how to turn them on.
- **An app could guess its way to a hidden name or number with rules,** so those tools only say which payments fit by the names that app can see (`RuleTools#visible_payments`). Rules it adds still sort every payment, which shows in the categories, so the consent page says so.
- Rules that an app adds, changes or removes go through `RuleChange`, a batch at a time, all or nothing. It keeps what the owner needs to undo it. A rule the owner changes is no longer the app's. An app that can't see everyone's names can't change a rule for an account that Tuppence can't see, as its words would show once it's in an ordinary category. Putting a rule back also opens the change it came from again, if that was undone in the meantime.
- **`find_payments` only says which rule sorted a payment if that rule fits the name the app sees,** for the same reason. Searching `list_rules` leaves out hidden words too, and an app that can't see every name gets the same answer about any rule that's in the way, whether or not its words are hidden. It can still work out that there's a hidden one if it guesses all of its words, as there can't be two, so the README says so.
- **The tools for single payments need `tuppence:sorting`,** which `SortingTools#sorting_app` checks. They go by a payment's id, and can move one that the owner sorted, which the preview says. Changes go through `SortingChange`, a batch at a time, all or nothing. Undoing puts back each payment that's still as the app left it, and remembers which, so that changes can be undone in any order.
- **The tools for transfers need `tuppence:transfers`,** which `TransferTools#transfers_app` checks. An app's answer is a `TransferRule`, made by `TransferChange`, a batch at a time, all or nothing. An app can't change what the owner has already answered. A kind of transfer is known to an app by an id that gives nothing away (`TransferTools#suggestion_id`), as its words can be a person's name. It can also give two payments that weren't suggested, and then `TransferFinder#kind_of` says which kind they are.
- **The owner's own names for payments need `tuppence:names`,** to see them (`ConnectedApp#sees_own_names?`) and to add them with `name_payments`, which also needs `sees_names` (`#names_payments?`). Names decide which payments belong together, so an app could otherwise guess a hidden one by calling something that and seeing what changes. Changes go through `NameChange`, a batch at a time, all or nothing, and it can be undone in any order, as with sorting. Undoing also makes an expected payment wait again if the name ticked it off. The Money page lists them.
- **The owner's notes need `tuppence:notes`,** to see them (`ConnectedApp#writes_notes?`) and to write them, with `write_notes` or along with a new expected payment. Changes go through `NoteChange`, a batch at a time, all or nothing, and can be undone in any order. What an app sends replaces the whole note, so it's refused if it can't have seen all of it: if a number in it is hidden, if it's a transfer, or if the payment has arrived and has another note (`ExpectedPayment#note_together?`). Otherwise one on an expected payment that has arrived changes on both. The Money page lists them.
- **What the owner would like apps to know about them (`User#about_owner`) needs `tuppence:about_you`,** to see it (`ConnectedApp#knows_owner?`) and to change it. `ToolAnswers#answer_with` adds it to every answer as `about_owner`, for the same reason as the style. An app only adds lines and takes them out, with `change_about_owner`, so it can't lose what it can't see or what has been written since. It can't send a line with a long number in it, or it could guess its way to a hidden one. It has to have the owner's yes first, as what's there reaches every app that may see it, in every chat. Changes go through `AboutChange`, and the latest can be undone while it's all as the app left it. "I" is Tuppence, so never call this "about me".
- **`AiStyle` is how the owner wants apps to talk,** chosen on the AI apps page. `ToolAnswers#answer_with` adds it to every answer as `style`, and `ToolAnswers#output_schema` to every tool's schema, so a new tool gets it by using those and `connected_app`. It isn't in the server's instructions, as apps may keep those for a long time. Its `ALWAYS` goes with every style, and keeps it from changing the amounts or joking about serious problems.
- **Apps remember what a tool's answers look like from when they connected,** and some refuse anything else. `AnswerSchema` tells them there can be more fields, so adding one is safe, while Tuppence still refuses to send one that isn't in the schema. Removing a required field or adding a value to an `enum` can still break them until they reconnect, so avoid it, and say so in the pull request if it can't be helped.
- A tool's description tells the AI when to use it. Its annotations say whether it changes anything.

## Signing in

One owner, signing in with passkeys. The `webauthn` gem does the cryptography: never write any.

- **Every page is private** unless its controller says `open_to_everyone` (`app/controllers/concerns/authentication.rb`). `test/integration/private_by_default_test.rb` checks every route, and lists the open ones.
- `/mcp` isn't a controller, so none of this covers it. The next section does.
- `app/controllers/concerns/passkey_checks.rb` is the server's half of using a passkey, and `app/javascript/controllers/passkey_controller.js` the browser's.
- **Only hashes are stored** of session tokens and one-time codes. Keep codes, tokens and what passkeys send out of the logs (`config/initializers/filter_parameter_logging.rb`).
- Anything a stranger can send a guess to needs `limit_attempts`.
- Turbo ignores a failed form response that isn't an HTML page, so always render one.
- Turbo loads a page early when the pointer rests on its link. Those requests never save the session cookie (`leave_session_alone`), as they could wipe out the message from a save that's happening at the same time. So nothing a page puts in the session may matter until it's really opened.
- A page showing a secret once needs Turbo's `no-cache` tag in `content_for :head`, as `recovery_codes/create.html.haml` has.
- In tests, use `sign_in_as_owner`, or `sign_in_browser` in system tests (`test/sign_in_helpers.rb`). Passkeys need `localhost`, not `127.0.0.1`.
- To claim your development copy: `bin/rails tuppence:setup_code`. `tuppence:recovery_code` gets you back in.

## Letting AI apps in

Apps get in with OAuth. Doorkeeper asks the owner and gives out tokens (`config/initializers/doorkeeper.rb`), and the `mcp` gem checks them at `/mcp` through `app/mcp/token_verifier.rb`. Don't write what either already does.

- **Only apps in `TUPPENCE_ALLOWED_APPS` are let in,** and only their documents are ever fetched. Apps can't register.
- **Everything an app has belongs to one `ConnectedApp`.** Destroying it is how to cut an app off, and what `OauthAccessToken#revoke` does. Reusing a code or a refresh token does it too.
- Tokens are for `Rails.configuration.x.mcp_url`, which comes from the settings and `PORT`, never from the request.
- If a scope starts to cover more than its owner agreed to, make the apps ask again, as the `AskAppsToConnectAgain` migration does.
- Every app needs `tuppence:read`, which `TokenVerifier` checks. Any other scope is a box on the consent page that the owner can untick. They're all ticked to start with, as the owner chose, so say plainly what each one allows. So far there are `tuppence:rules`, `tuppence:sorting`, `tuppence:transfers`, `tuppence:plans`, `tuppence:change_plans`, `tuppence:buckets`, `tuppence:expected`, `tuppence:names`, `tuppence:notes` and `tuppence:about_you`. A tool that changes anything else needs a new one, in `config/initializers/doorkeeper.rb`, `McpEndpoint::OPTIONAL_SCOPES` and `config/locales/en.yml`, and its own check.
- The consent page's form leads to another site, so it's outside Turbo, and only that page has no `form-action` in its security policy.
- Controllers built on Doorkeeper's need `layout "application"`.
- In tests, `ConnectedAppHelpers` has a pretend app. Nothing is fetched from the internet.

## Backups

`Backup.make` copies the database with SQLite's `VACUUM INTO`, encrypts it with `age` and sends it to S3-style storage (`BackupStorage`). [docs/BACKUPS.md](docs/BACKUPS.md) is the guide: keep it in step.

- **The secret key never comes near the server,** not even to check a backup. Tuppence only has the public key.
- **Tuppence only adds backups.** The storage locks them and deletes old ones, so don't write code that deletes any.
- Everything worth keeping belongs in the main database. The queue's isn't backed up.
- **Releases are made by release please,** run by hand on GitHub. It works out the version from the commits, and changes `version.txt`, `CHANGELOG.md` and `.github/.release-please-manifest.json`, so never edit those. The app reads its version from `version.txt` (`Rails.configuration.x.version`). If a self-hoster has to do anything when updating, the commit needs a `BREAKING CHANGE: ` footer that says what, as the guide sends them there.
- `bin/install-age` pins age's version for the Docker image and CI. Debian's is too old for the quantum-resistant keys.
- In tests, `BackupHelpers` has pretend storage. Nothing is sent over the internet.

## klods CSS and JavaScript

Tuppence serves its own copies: `vendor/assets/stylesheets/klods.css`, with its fonts, and `vendor/javascript/klods-js.js`. Don't edit them. `bin/update-klods` replaces them with the latest from npm; Update please only updates gems, so it doesn't.

The content security policy blocks inline event handlers. `Klods.inline_js = false` (`config/initializers/klods.rb`) makes klods-ruby's `modal`, `tabs`, `toast`, `copy_button`, `bottom_nav_more` and the rest use data attributes instead, and the gem's own script, which `application.js` imports, makes them work. **An `onclick` of your own doesn't work**: use a Stimulus controller. Inline `style:` attributes are blocked too, so use classes.

## HAML + klods patterns

All klods builders are available in every view — no include needed.

**Block syntax** (preferred for nesting):
```haml
= stack({ gap: 4 }) do
  = prose do
    = h1({ id: "welcome" }, "Welcome!")
    = p("Some text.")
  = cluster({ gap: 2 }) do
    = button({ variant: "primary" }, "Save")
    = button("Cancel")
```

**Variable assignment** (for one-liners or reuse):
```haml
- actions = cluster({ gap: 2 }, [button({ variant: "primary" }, "Save"), button("Cancel")])
= stack({ gap: 4 }) do
  = prose do
    = h1("Title")
  = actions
```

**One rule**: `=` output lines must be a single Ruby expression. Multi-line array literals break under HAML 6 because it inserts a semicolon after `[`. Use `do` blocks or `- var =` instead.

**Alerts**: Rails' own `alert` helper, for flash messages, hides klods' one. Write `alert_box({ variant: "info" }, "…")`, or `.klods-alert.klods-alert--info`, instead.

**Forms** — klods' own form builder is the default. The browser enforces its `required:`. Use `f.klods_field` for `<input>` elements, `f.klods_textarea` for textareas, and `f.klods_select` for selects:
```haml
= form_with model: @user do |f|
  = stack({ gap: 4 }) do
    = f.klods_field :email, label: "Email", type: :email
    = f.klods_field :password, label: "Password", type: :password, required: true
    = f.klods_select :role, [["Admin", "admin"], ["User", "user"]], label: "Role"
    = f.klods_textarea :bio, label: "Bio", help: "A short description."
    = f.klods_submit "Save"
```
`klods_field` `type:` accepts `:text` (default), `:email`, `:password`, `:tel`, `:url`, `:number`, `:date`, `:search`. Validation errors from `object.errors` are shown automatically on all three methods.

**Per-view title and sidebar**:
```haml
- content_for :title, "My Page"
- content_for :sidebar, toc({ sub: true }, [toc_item(toc_link({ href: "#section" }, "Section"))])
```
The layout's sidebar lists every page, so add new ones to `SidebarHelper`. `:sidebar` is optional: it's the sections of the current page, shown under its name. If some sections aren't always there, write their headings with `sidebar_heading` instead, which adds each one as it's shown. Under Accounts, the layout lists the owner's accounts there instead (`SidebarHelper`).

## Layout

`app/views/layouts/application.html.haml` builds the page shell: the sidebar, a header and a menu along the bottom for phones, and the content. `SidebarHelper` lists the pages in both menus. `Klods::Core.raw(...)` is needed around HTML that's already rendered (from `yield` or `content_for`), so it isn't escaped twice.

## Look

- **Colours are only set in `app/assets/stylesheets/look.css`,** once for light and once for dark, which follow the owner's device. Everything else uses the variables. Check contrast after changing one.
- Lists, cards and charts sit on "paper": `.klods-list`, `.klods-card`, or `.paper` for anything else.
- `LookHelper` has the menus' icons, and `bubble`, an emoji in a soft circle, for a list item's `lead:`.
- Payments are listed with `movements/_days`, under the day they happened.
- **Anything listed by currency starts with the owner's main one** (`User#main_currency`, which may be empty). Sort with `User#currency_order`, never by the code alone. `Trends.currencies` and the shops put the busiest next. Wherever two currencies are shown together, say which is which in words, with `in_currency` or `Money::NAMES`.
- **The owner can turn off AI features and number labels** on the settings page (`User#ai_features`, `User#number_labels`). Anything new about AI apps has to check `Current.user.ai_features?`, or use `shared/_ask_an_app`, which does, and a page about them needs `require_ai_features`. While it's off, `ConnectedApp.active` has none, so nothing gets in at `/mcp`. What an app has already changed stays visible, so that it can be undone. Counts of what's waiting have to check `number_labels?`.
- **A payment opens on top of the page it was clicked on, and so does adding one** (`layouts/_modal`, `modal_controller.js`). Put `data: { modal: true }` on the link, or on the list item around it. The page it leads to needs a `modal` frame when `turbo_frame_request?`, and once something is saved, it answers with a refresh, as `MovementsController#finish` does. The same address still works as a page by itself. Signing in does this on the front page, with a frame of its own (`sign_ins/new`), so that it never opens on top of someone's money.
- Pages for whoever isn't signed in yet are a card on green hills: put them in `render "shared/door"`.
- **Good news pops up near the bottom of the screen** (`layouts/_toast`), so set `notice:`. Problems stay at the top of the page, so set `alert:` for those. When something couldn't be sent at all, `layouts/_unsent` says so near the bottom, and the page keeps what was typed. It may have been saved all the same, so a form that adds a payment needs `shared/_sent_once`, and its controller `SentForm.once`, so that sending it again doesn't add another.
- Keep pages short: one line at the top, and any longer explanation in `details`.
- **Every page starts in the same order:** its title, a line about it, any explanation or help from an AI app, the buttons, and then what's there. So do the sections further down. An account's page is the exception, as its balance and chart come first. `test/integration/page_order_test.rb` checks it, so add new pages there.
- **Links to other months or pages go above everything they change,** never below it, with `shared/_months` or `shared/_pages`. If that's only part of the page, they go under its heading, and lead back to it with an `anchor:`.
- Tuppence is a copper coin with a sprout: `shared/_mascot`, and `public/icon.svg`. `mood:` can be `:happy`, `:sad` or `:asleep`, for a big one in `empty_state`. Keep those rare, and never make them sad about the owner's money, only about their own problems. The PNGs are made from the icon, with square corners and more room in `icon-square.png`, as phones cut it to their own shape.
- **When Tuppence can't be reached,** `public/service-worker.js` shows `public/offline.html`. It must never keep a page about the owner's money. After changing a file it keeps, change the name in it too, as `test/integration/offline_test.rb` says. It isn't used in development.
- **The front page is for everyone but the owner** (`home/welcome`, `WelcomeHelper`, `welcome.css`), so it must never say anything about them or their money. Its commands have to match the README and docs/SELF_HOSTING.md, which a test checks. Its pictures are from `bin/screenshots`, with made-up money: run it after changing how the pages in them look. It also makes the picture for sharing the page, from `test/screenshots/social.html`, whose words and mascot are its own copy.
- The font is Nunito, in `app/assets/fonts` with its licence. `public/nunito.woff2` is a link to it, so that the error pages, which are plain files, can find it at an address that never changes.

## Commands

```sh
bin/setup                     # install gems and prepare the database
bin/rails server              # http://localhost:3000
bin/rails test                # tests
bin/rails test:system         # tests in Chrome, which also catch what the security policy blocks
bin/standardrb                # style (--fix to correct it)
bin/brakeman --no-pager       # security
bin/update-klods              # latest klods CSS and JavaScript
bin/screenshots               # the front page's pictures, after changing how Tuppence looks
```

Check new pages at the width of a small phone, 360 pixels. Chrome's window stops at 500, so resizing it isn't enough: use `on_a_phone` in system tests.

Before calling anything done, run the tests, system tests, StandardRB and Brakeman. GitHub Actions runs them all on pull requests, but it doesn't build the Docker image, so do that too after changing the `Dockerfile` or a gem.
