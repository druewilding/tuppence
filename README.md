# Tuppence

> A personal money tracker that you host yourself and can chat to through Claude and other AI apps.

Tuppence is a Rails web app that will keep track of your spending, bills and savings. It has its own remote [MCP](https://modelcontextprotocol.io) server, so you can ask Claude, or another AI app that supports MCP, "what's safe to spend?" from your phone and get an answer from your own server.

**Tuppence is just getting started.** So far your AI app can ask it what's safe to spend, and it answers with made-up money. Its website needs a passkey, but `/mcp`, the address AI apps use, has no sign-in yet. Anyone who can reach your copy can ask it too, so don't put anything private in it. [The roadmap](docs/ROADMAP.md) says what's coming.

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

Use `localhost` rather than `127.0.0.1`, as passkeys need a name.

### Or with Docker

This runs Tuppence as it would run on a server:

```sh
docker build -t tuppence .
docker run -d -p 3000:3000 -v tuppence_storage:/rails/storage \
  -e SECRET_KEY_BASE=$(openssl rand -hex 64) --name tuppence tuppence
```

Get your setup code with `docker exec tuppence bin/rails tuppence:setup_code`.

Your database is in the `tuppence_storage` volume, so it's still there when you replace the container.

## Signing in

Tuppence has one owner, who signs in with a [passkey](https://fidoalliance.org/passkeys/): your device checks your fingerprint, face or PIN, and there's no password to remember or steal. The first person with a setup code becomes the owner. After that, nobody else can sign up.

The Security page is where you:

- **add more passkeys**, such as one for your phone and one for your computer
- **make recovery codes**, which each get you back in once if you lose your passkeys. Do this straight away
- **see where you're signed in**, and sign out anywhere else

If you lose your passkeys and your recovery codes, make a new code on the computer Tuppence runs on:

```sh
bin/rails tuppence:recovery_code
```

A passkey only works at the address it was made for, so if you change `TUPPENCE_HOST`, you'll need a recovery code to add a new one.

## Ask your AI app about it

MCP is an open standard for how AI apps, such as Claude, talk to other programs. Many MCP servers are local: the app starts them on your computer, and only that computer can use them. Tuppence is a **remote MCP server**: it has a web address, so once it's online you can use it from anywhere, including your phone, with your computer switched off.

It's at `/mcp`, and has one tool:

| Tool            | What it does                                                                                             |
| --------------- | -------------------------------------------------------------------------------------------------------- |
| `safe_to_spend` | Says what you can spend in each currency, after bills and money set aside. For now, the money is made up |

### From your phone or the web

[Put Tuppence online](docs/SELF_HOSTING.md), then add `https://tuppence.example.com/mcp`, with your own address, to your AI app. In Claude, that's a custom connector on [claude.ai](https://claude.ai/customize/connectors). Your copy's "Connect an AI app" page, at `/connect`, has your address ready to copy and goes through each step.

Tuppence has only been tested with Claude so far, but any app that supports remote MCP servers should work.

### On your own computer

You can try it before putting it online. With Tuppence running on your computer, connect an app that's on it too, such as [Claude Code](https://claude.com/claude-code):

```sh
claude mcp add --transport http tuppence http://localhost:3000/mcp
```

Then start `claude` and ask "what's safe to spend?". To disconnect it, run `claude mcp remove tuppence`.

To see what Tuppence tells an app, use the [MCP Inspector](https://github.com/modelcontextprotocol/inspector), which needs Node:

```sh
npx @modelcontextprotocol/inspector
```

Choose Streamable HTTP, enter `http://localhost:3000/mcp` and connect. `safe_to_spend` is under Tools.

## Settings

Settings are environment variables. [`.env.example`](.env.example) explains each one, and they all have a default except `SECRET_KEY_BASE`, which you need in production.

| Setting              | What it's for                               | Default     |
| -------------------- | ------------------------------------------- | ----------- |
| `TUPPENCE_HOST`      | The only address Tuppence, and its passkeys, work at | `localhost` |
| `TUPPENCE_TIME_ZONE` | When your days and months start             | `UTC`       |
| `SECRET_KEY_BASE`    | Signs cookies. Keep it secret               | none        |
| `RAILS_LOG_LEVEL`    | How much to write in the log, in production | `info`      |

To use a `.env` file with Docker, add `--env-file .env` in place of `-e SECRET_KEY_BASE=…`. Rails doesn't read the file by itself.

## Put it online

[Hosting your own Tuppence](docs/SELF_HOSTING.md) goes through it step by step: a small server, a domain, HTTPS and deploying with Kamal.

## Development

```sh
bin/rails test           # tests
bin/rails test:system    # tests in a browser (needs Chrome)
bin/standardrb           # code style
bin/brakeman             # security checks
bin/update-klods         # get the latest klods CSS and JavaScript
```

Tests, examples and screenshots only ever use made-up money.

## What it's made with

- [Rails](https://rubyonrails.org), with [Hotwire](https://hotwired.dev) and no Node build step
- [SQLite](https://sqlite.org), so your data is one file that's easy to back up
- [klods](https://www.druewilding.com/klods/), for how it looks

## Licence

[MIT](LICENSE)
