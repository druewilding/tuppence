# Hosting your own Tuppence

This puts Tuppence on a small server of your own, with HTTPS, using [Kamal](https://kamal-deploy.org). You build the app on your own computer, and Kamal sends it to the server and starts it there.

You'll need:

- a domain name whose DNS you can change
- Docker running on your own computer, and Tuppence [set up there](../README.md#try-it-on-your-own-computer)
- an SSH key. `ls ~/.ssh/*.pub` lists the ones you have, and `ssh-keygen -t ed25519` makes one

The steps are for [Hetzner](https://www.hetzner.com/cloud), but any server running Ubuntu with its own IPv4 address will do.

## 1. Make a firewall

In [Hetzner Console](https://console.hetzner.com), open your project, then **Firewalls** → **Create Firewall**. Give it these inbound rules, each open to any IPv4 and IPv6 address, and no outbound rules:

| Protocol | Port | For                                          |
| -------- | ---- | -------------------------------------------- |
| TCP      | 22   | SSH, which is how you get in                 |
| TCP      | 80   | HTTP, which sends visitors to HTTPS          |
| TCP      | 443  | HTTPS, which also proves the address is yours |

Everything else is blocked.

## 2. Create the server

**Servers** → **Add server**, then:

- **Type:** 2 GB of memory or more. If your computer is a Mac with Apple silicon, an Arm server (CAX) is the best choice, since your Mac can build for it directly. If your computer has an Intel or AMD processor, choose an Intel or AMD server (CX or CPX) for the same reason. The other way round is slower, and may need extra setup in Docker.
- **Location:** wherever is nearest. It can't be changed later.
- **Image:** Ubuntu 26.04
- **Networking:** keep the public IPv4 address. Claude, for one, can only reach servers that have one.
- **SSH key:** add your public key, such as the contents of `~/.ssh/id_ed25519.pub`. Never the file without `.pub`.
- **Firewall:** the one you just made
- **Cloud config:** the whole of [`config/cloud-init.yml`](../config/cloud-init.yml). It installs Docker, turns off passwords for SSH and turns on automatic security updates.

The server takes a few minutes to set itself up, and restarts once. To see whether it's ready, run this with your server's IPv4 address in place of `203.0.113.10`:

```sh
ssh root@203.0.113.10 "cloud-init status --wait; docker --version"
```

The first time, SSH asks whether you trust the server. Say yes. If the connection drops while you wait, that's the restart: run it again. It's ready when it prints a Docker version. On Hetzner, `status: error` can appear as well, about finding the network early on; that's harmless if you could connect.

## 3. Point your domain at it

Where you manage your domain's DNS, add a record:

| Type | Name       | Value                      |
| ---- | ---------- | -------------------------- |
| A    | `tuppence` | your server's IPv4 address |

Don't add an AAAA record unless you've set the server up for IPv6. Check it before going on, with your own address, since the HTTPS certificate depends on it:

```sh
dig +short tuppence.example.com
```

It should print your server's address and nothing else.

## 4. Fill in your settings

Start from the newest release rather than whatever was changed last. The [releases page](https://github.com/druewilding/tuppence/releases) says which one that is. Put its number in place of `v0.0.0`, which isn't a real one:

```sh
git fetch --tags
git checkout v0.0.0 && bin/setup && cp .env.example .env
```

Git says you're in a "detached HEAD" state, which is fine if you don't plan to change the code.

Open `.env` in a text editor and fill in these five. Most lines in it start with `#`, which turns them off, so remove the `#` and the space after it from each one you set:

| Setting                | What to put there                                                              |
| ---------------------- | ------------------------------------------------------------------------------ |
| `TUPPENCE_HOST`        | your address, such as `tuppence.example.com`, without `https://`               |
| `TUPPENCE_TIME_ZONE`   | your time zone, such as `Europe/Copenhagen`                                    |
| `SECRET_KEY_BASE`      | what `openssl rand -hex 64` prints                                             |
| `TUPPENCE_SERVER_IP`   | your server's IPv4 address                                                     |
| `TUPPENCE_SERVER_ARCH` | `arm64` for an Arm server (CAX), or `amd64` for an Intel or AMD one (CX or CPX) |

Leave the rest for now: steps 8 and 9 come back to them. Git ignores `.env`, so keep a copy of `SECRET_KEY_BASE` in your password manager.

## 5. Deploy

```sh
bin/kamal setup
```

The first time takes a few minutes, and prints a lot. It has worked if it ends with "Finished all in" and there's no `ERROR` above that. Then open your address in a browser, and you should see "Claim your Tuppence". The first visit can take a few seconds, while Tuppence gets its HTTPS certificate.

## 6. Make it yours

Tuppence belongs to whoever uses its setup code first, so do this straight away:

```sh
bin/kamal setup-code
```

It prints the code, and the page to enter it on. Open that page, enter the code and make a passkey. The code works once, within an hour, and nobody else can sign up afterwards.

From then on, anyone else who opens your address sees a front page about Tuppence, with a button for you to sign in. It says nothing about you.

Then, on the Security page, make recovery codes and save them somewhere safe. Add a passkey for your phone there too: choose the option for another device and scan the code with your phone.

## 7. Connect your AI app

Choose **AI apps** in the menu and follow the steps for your app. When it sends you to Tuppence, check that it's the app you're connecting, then choose **Allow**.

Connecting Claude on the web connects it on your phone too, as long as you use the same account.

## 8. Turn on backups

Until you do, deleting the server deletes everything Tuppence knows. [Backups](BACKUPS.md) goes through it, and through getting your data back.

## 9. Connect your bank

Tuppence can fetch your payments, so you don't have to type them in. [Connecting your bank](BANKS.md) goes through it.

## Updating

Your menu says which version you have, next to **Sign out**, and links to the [releases page](https://github.com/druewilding/tuppence/releases). To move to a newer one:

1. Read the notes of every release since yours. If there's anything for you to do, it's under **BREAKING CHANGES**.
2. Back up, with `bin/kamal backup`, as going back to an older version doesn't undo changes to the database.
3. Get the new version and deploy it, with its number in place of `v0.0.0`:

```sh
git fetch --tags
git checkout v0.0.0 && bundle install && bin/kamal deploy
```

If it says you need another version of Ruby, install the one in `.ruby-version` first.

When it's done, the bottom of your front page says the new version, even if you're signed out.

## Afterwards

| To                         | Run                             |
| -------------------------- | ------------------------------- |
| Deploy again, such as after changing `.env` | `bin/kamal deploy` |
| Read the log, until you press Ctrl+C | `bin/kamal logs`      |
| Get back in without a passkey | `bin/kamal recovery-code`   |
| Back up now                | `bin/kamal backup`              |
| Open a Rails console       | `bin/kamal console`             |
| Go back to an earlier release, with its number in place of `v0.0.0` | `bin/kamal rollback $(git rev-parse v0.0.0)` |
| See which versions you can go back to | `bin/kamal app containers` |

Kamal knows each version by its commit, which is the long code at the end of each container's name. The server only keeps the last few.

Kamal deploys your last commit, so changes you haven't committed are left out.

Docker keeps parts of each build on your computer, so the next one is quicker. After each deploy, `.kamal/hooks/post-deploy` trims them to 3 GB. That includes any from other apps you deploy with Kamal and a registry on your own computer.

The database is in a Docker volume called `tuppence_storage` on the server.

## If something goes wrong

- **`Permission denied (publickey)`:** the server doesn't have your key, or your key has a passphrase and SSH can't ask for it. `ssh-add ~/.ssh/id_ed25519` fixes the second.
- **The certificate doesn't work:** check `dig` again, and that the firewall allows ports 80 and 443. `bin/kamal proxy logs` says why.
- **Your passkey isn't offered:** passkeys only work at the address they were made for. If you've changed `TUPPENCE_HOST`, get back in with a recovery code and add a new one.
- **"I can't connect that app":** the app isn't in `TUPPENCE_ALLOWED_APPS`, or your server couldn't fetch the document that says who it is. `bin/kamal logs` says which.
- **A backup didn't work:** the Backups page says why. Once you've fixed it, try again with `bin/kamal backup`.
- **An app stops working:** look for it on the AI apps page, which only shows apps that can still ask. If it's gone, connect it again from the app. Changing `TUPPENCE_HOST` cuts off every app, and changing `TUPPENCE_ALLOWED_APPS` cuts off any you leave out.
- **"404 — Not Found", or no secure connection:** `TUPPENCE_HOST` may not match the address in your browser. Fix it in `.env` and deploy again.
- **`exec format error`:** the app was built for another kind of processor. `ssh root@203.0.113.10 uname -m`, with your server's address, says which one it has: `aarch64` means `arm64`, and `x86_64` means `amd64`. Set `TUPPENCE_SERVER_ARCH` to that and deploy again.
