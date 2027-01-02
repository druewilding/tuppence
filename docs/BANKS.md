# Connecting your bank

Tuppence can fetch your payments and balances from your bank, so you don't have to type them in. It does this through [Enable Banking](https://enablebanking.com), a licensed company that talks to banks in most of Europe. It's free for reading your own accounts. Free applications can't use UK banks, but Tuppence can [connect to Monzo](#monzo) without it, and you can bring in [files from NatWest](#files-from-natwest).

- **It can only look.** Tuppence never asks for permission to make payments, and you sign in at your bank, not in Tuppence.
- **You use your own Enable Banking account.** Your payments pass through Enable Banking on their way to your server, and nobody else's.
- **You approve each bank yourself,** and again when the approval runs out. That's after about 180 days at most banks.

On your own computer there's a pretend bank with made-up money, so you can try it all before setting anything up. It goes away once the settings below are filled in, and it's never there in production.

For Monzo, skip to [its own section](#monzo). Everything from here to there is for Enable Banking, though [Good to know](#good-to-know) is for both.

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

From then on, Tuppence fetches new payments by itself every night, from 5 in the morning in your time zone (`TUPPENCE_TIME_ZONE`). Press **Fetch now** on the account's page whenever you want the latest sooner, or **Fetch from all my banks** on the home page or the Accounts page to do them all at once. Payments show up once they've settled, which can take a few days for cards.

## When the approval runs out

The home page tells you a week before, and again if your bank stops letting Tuppence in. Choose **Approve it again** there, and Tuppence carries on with the same accounts. Payments you missed in between arrive with the next fetch, as far back as your bank still goes.

## Good to know

- **Nothing happens at night on your own computer.** Only a copy that's online fetches by itself.
- **If a night's fetch fails,** Tuppence tries again about every six hours. If nothing has worked for two days, whatever the reason, the home page says so.
- **The first fetch is always yours.** If it fails, Tuppence doesn't try again by itself, since your bank may give less history by then. The account's page says what to do.
- **Moving money between two connected accounts** shows up as money out of one and money in to the other, until you say it's a transfer. The Transfers page finds the same amount leaving one account and arriving in another up to a week later, which leaves room for weekends and bank holidays. Say yes to a kind of transfer once, and Tuppence joins up new ones like it after each fetch.
  - It only looks at payments you haven't sorted yourself, and never at card payments in shops.
  - **If the money changes currency,** such as through Wise, the amounts don't match. So Tuppence looks for at least three that cost a similar price, with fees, and shows you all of them before you say yes. The money can also arrive up to a week before your first bank writes down that it left. After that, new ones join up if they cost within about 10% of the last few. If one takes much longer than usual, Tuppence waits a few days in case a better match turns up. Tuppence never looks up an exchange rate.
  - A transfer has the day the money left.
  - Undo separates every transfer of that kind. To separate just one, open it and choose "This isn't a transfer". Tuppence won't join those two again, but it can still match either with another. If you change a transfer's accounts or amount, it's yours, and Undo leaves it as it is.
- **Moving money to or from an account that isn't connected** only has one side, so there's nothing to join up. Add the other account under "Accounts I can't see" on the Transfers page, with a rule for its payments. If you connect it later, the Transfers page can still join up what the rule sorted.
- **Deleting a payment** keeps it away: it doesn't come back with the next fetch.
- **Stop fetching** and **Disconnect** both leave everything that has already arrived.
- **Tuppence keeps what the bank said about each payment** in its database, including any account numbers at the other end. That's in your encrypted backups too. AI apps you've connected see shops, amounts and dates, but never account numbers. Who you paid is hidden unless it looks like a business, or you choose to show them on the AI apps page.
- When you press Fetch now or Fetch from all my banks, your bank is told your IP address and which browser you use. That's how it knows you're there, and banks limit how often apps can ask without you.

## Monzo

Monzo is in the UK, which Enable Banking doesn't offer to free applications. But it has [its own way in](https://docs.monzo.com) for reading your own account, and it's free. You don't need Enable Banking for it.

### 1. Make a client at Monzo

Sign in at [developers.monzo.com](https://developers.monzo.com) with the email address you use for Monzo, and approve it in Monzo's app. Then choose **Clients → New OAuth Client**:

- **Name:** Tuppence
- **Logo URL:** `https://tuppence.example.com/icon-square.png`, with your own address
- **Redirect URL:** `https://tuppence.example.com/monzo/approved`, with your own address. It has to match exactly
- **Description:** anything
- **Confidentiality:** Confidential. Otherwise Tuppence is only let in for a few hours

If nothing happens when you submit it, look in Monzo's app for something to approve, and try again.

### 2. Fill in your settings

In `.env`, set `TUPPENCE_MONZO_CLIENT_ID` and `TUPPENCE_MONZO_CLIENT_SECRET` to what Monzo gives you. Keep the secret in your password manager too. Then deploy:

```sh
bin/kamal deploy
```

### 3. Connect

1. In Tuppence, choose **Accounts → Add an account → Connect a bank**, then United Kingdom and Monzo.
2. Sign in to Monzo. It sends you an email with a link, so open that in the same browser.
3. Tuppence asks you to approve it in Monzo's app. Do that, then come back and press the button. **Do it within five minutes,** as Monzo only gives its full history for that long, and about 90 days after that.
4. Choose which accounts to bring in. There's no hurry with this part: Tuppence keeps your older payments for a week while you decide.

### Good to know about Monzo

- **It lasts 90 days.** The home page tells you a week before. Approving it again takes the same steps, and Tuppence carries on with the same accounts.
- **If it has been off for more than about three months,** some payments may be too old for Monzo to give any more. The account's page says which days could be missing. Approve it again, and press the button within five minutes, to fill them in.
- **Each pot is an account of its own.** Bring it in, and the Transfers page finds what you move in and out of it, such as when Monzo rounds up what you pay. Say yes once for each direction, and it no longer counts as spending or income. If you'd rather not bring a pot in, add it under "Accounts I can't see" instead.
- **Interest in a pot** isn't something Monzo tells Tuppence about. The account's page says when the bank has more than Tuppence makes it, and you can add the difference by hand.
- **A new pot** shows up the next time you approve Monzo. If you delete one, what's already here stays.
- **Payments show up once they've settled,** like with other banks, but on the day you made them. Monzo never says that about a few of them, so after 60 days they count as settled anyway. If Monzo changes one or lets it go after that, so does Tuppence, as long as it's still in the last 88 days. Declined ones never show up.
- **Tuppence only reads, but Monzo doesn't have a way to promise that.** What it gives Tuppence could also move money between your own account and your pots, though not to anyone else. Tuppence has no code for that. It keeps its way in encrypted with a key made from `SECRET_KEY_BASE`, which isn't in the database or its backups. If you change `SECRET_KEY_BASE`, approve Monzo again.
- **To stop it,** choose Disconnect in Tuppence. You can also remove it in Monzo's app.
- It reads your own account and joint accounts, but not Flex, loans or business accounts.

## Files from NatWest

Enable Banking lists NatWest, but doesn't let you link UK accounts to a free application (checked in December 2026). So for a NatWest account you download your payments and give Tuppence the file.

1. In NatWest's online banking, download the payments for **one account** as a CSV file. If it won't give you your whole history at once, make several files.
2. In Tuppence, choose **Accounts → Add an account → Choose a file**. For later files, use **Bring in another file** on the account's page.
3. Check what's in it, and say which account it's for. Nothing is added until you do. Tuppence recognises the account next time.

- **Tuppence reminds you** on the home page a week after your last file, with the day to download each account from.
- **Files can overlap, and come in any order.** Payments that are already there aren't added twice. A few days of overlap is a good idea.
- **Each payment comes with the balance after it,** so Tuppence can tell if any are missing, within a file or between two. The account's page says which days to download again, and until then its balance is out by whatever is missing.
- **An older file moves the account's start back,** to the first day in the file and what the bank says was in it then. That replaces a starting balance you typed yourself.
- **It reads current accounts and savings, but not credit cards.**
- **Your rules sort these payments too.** NatWest doesn't say what type of shop a card payment was to, so rules for a type of shop don't fit, apart from cash machines.
- **Money you send between countries,** such as through Wise, leaves in one currency and arrives in another. The Transfers page can match it up once it has seen three or more. Until then, you can add an account called Wise under "Accounts I can't see", with rules for both sides, so that it doesn't count as spending or income.
- **Tuppence doesn't keep the file,** or your account number. It keeps what the file said about each payment, and a scrambled fingerprint that recognises the account. Long numbers inside payments, such as the other account's, are cut down to their last four digits. The fingerprint depends on `SECRET_KEY_BASE`, so if you change that, Tuppence asks which account the next file is for.

## If something isn't right

- **No accounts after approving:** link them at Enable Banking first (step 2), then approve again.
- **"Enable Banking doesn't know this copy's address":** the redirect URL doesn't match. Compare it with step 1.
- **The balance doesn't match:** payments that haven't settled are the usual reason. If it stays that way, change what was in the account at the start.
- **Payments have odd names, or details are missing:** `bin/kamal bank-report` says which details your banks fill in, and how often. It doesn't say what's in them, so it's safe to share in a bug report.
