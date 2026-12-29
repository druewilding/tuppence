# Connecting your bank

Tuppence can fetch your payments and balances from your bank, so you don't have to type them in. It does this through [Enable Banking](https://enablebanking.com), a licensed company that talks to banks in most of Europe. It doesn't cover the UK. It's free for reading your own accounts.

- **It can only look.** Tuppence never asks for permission to make payments, and you sign in at your bank, not in Tuppence.
- **You use your own Enable Banking account.** Your payments pass through Enable Banking on their way to your server, and nobody else's.
- **You approve each bank yourself,** and again when the approval runs out. That's after about 180 days at most banks.

On your own computer there's a pretend bank with made-up money, so you can try it all before setting anything up. It goes away once the settings below are filled in, and it's never there in production.

## 1. Make an application at Enable Banking

Create an account at [enablebanking.com](https://enablebanking.com), and check that your bank is in their list. Then add an application under **API applications** in the control panel:

- **Environment:** Production. The sandbox only has test banks
- **Private key:** let your browser make it. It downloads a `.pem` file. Keep that private
- **Name and description:** anything, such as Tuppence
- **Redirect URL:** `https://tuppence.example.com/banks/approved`, with your own address. It has to match exactly
- **Email, privacy and terms addresses:** they ask for these because most applications are for other people. Yours is only for you, so use your own email and your own site

## 2. Link your accounts

The new application starts out inactive. Choose **Activate by linking accounts**, and go through it for each bank that you want to use. An application like this only ever sees the accounts that you link here, so nobody else could use it, and Enable Banking doesn't need a contract.

This doesn't connect them to Tuppence yet. That's step 4.

## 3. Fill in your settings

In `.env`, set `TUPPENCE_ENABLE_BANKING_APP_ID` to the application's ID, not the name you gave it. It's the name of the `.pem` file, without `.pem`, and looks like `00000000-0000-0000-0000-000000000000`. Then turn the key into one line, which this does:

```sh
base64 < your-application.pem | tr -d '\n'
```

Set `TUPPENCE_ENABLE_BANKING_KEY` to what it prints. Save the `.pem` file in your password manager, delete the download, and deploy:

```sh
bin/kamal deploy
```

## 4. Connect

In Tuppence, choose **Accounts → Add an account → Connect a bank**. Approve it at your bank, and choose which accounts to bring in. Do this within an hour of approving, as many banks only give their full history for that long, and about 90 days after that.

- **A new account** starts at its first payment. Tuppence works out what was in it to begin with, so that it ends up with the bank's balance.
- **An account you already have** keeps its start, and only gets payments from then on. Payments you've already added by hand are matched up rather than added twice. For earlier ones, change the day it keeps count from, and what was in it that day.

From then on, Tuppence fetches new payments by itself every night, from 5 in the morning in your time zone (`TUPPENCE_TIME_ZONE`). Press **Fetch now** on the account's page whenever you want the latest sooner. Payments show up once they've settled, which can take a few days for cards.

## When the approval runs out

The home page tells you a week before, and again if your bank stops letting Tuppence in. Choose **Approve it again** there, and Tuppence carries on with the same accounts. Payments you missed in between arrive with the next fetch, as far back as your bank still goes.

## Good to know

- **Nothing happens at night on your own computer.** Only a copy that's online fetches by itself.
- **If a night's fetch fails,** Tuppence tries again about every six hours. If nothing has worked for two days, whatever the reason, the home page says so.
- **The first fetch is always yours.** If it fails, Tuppence doesn't try again by itself, since your bank may give less history by then. The account's page says what to do.
- **Moving money between two connected accounts** shows up as money out of one and money in to the other, until you say it's a transfer. The Transfers page finds the same amount leaving one account and arriving in another up to a week later, which leaves room for weekends and bank holidays. Say yes to a kind of transfer once, and Tuppence joins up new ones like it after each fetch.
  - It only looks at payments you haven't sorted yourself, in the same currency, and never at card payments in shops.
  - A transfer has the day the money left.
  - Undo separates every transfer of that kind. To separate just one, open it and choose "This isn't a transfer". Tuppence won't join those two again, but it can still match either with another. If you change a transfer's accounts or amount, it's yours, and Undo leaves it as it is.
- **Moving money to or from an account that isn't connected** only has one side, so there's nothing to join up. Add the other account under "Accounts I can't see" on the Transfers page, with a rule for its payments. If you connect it later, the Transfers page can still join up what the rule sorted.
- **Deleting a payment** keeps it away: it doesn't come back with the next fetch.
- **Stop fetching** and **Disconnect** both leave everything that has already arrived.
- **Tuppence keeps what the bank said about each payment** in its database, including any account numbers at the other end. That's in your encrypted backups too. AI apps you've connected see shops, amounts and dates, but never account numbers. Who you paid is hidden unless it looks like a business, or you choose to show them on the Connected apps page.
- When you press Fetch now, your bank is told your IP address and which browser you use. That's how it knows you're there, and banks limit how often apps can ask without you.

## If something isn't right

- **No accounts after approving:** link them at Enable Banking first (step 2), then approve again.
- **"Enable Banking doesn't know this copy's address":** the redirect URL doesn't match. Compare it with step 1.
- **The balance doesn't match:** payments that haven't settled are the usual reason. If it stays that way, change what was in the account at the start.
- **Payments have odd names, or details are missing:** `bin/kamal bank-report` says which details your banks fill in, and how often. It doesn't say what's in them, so it's safe to share in a bug report.
