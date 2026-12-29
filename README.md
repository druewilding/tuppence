# Tuppence

> A personal money tracker that you host yourself and can chat to through Claude.

Tuppence is a Rails web app that will keep track of your spending, bills and savings. It will have its own [MCP](https://modelcontextprotocol.io) server, so you can ask Claude "what's safe to spend?" from your phone and get an answer from your own server.

**Tuppence is just getting started.** So far it's a home page and a database with nothing in it. There's no sign-in yet, so don't put it online with anything private in it. [The roadmap](docs/ROADMAP.md) says what's coming.

## Try it on your own computer

You'll need the Ruby version in [`.ruby-version`](.ruby-version).

```sh
git clone https://github.com/druewilding/tuppence
cd tuppence
bin/setup
bin/rails server
```

Then open [http://localhost:3000](http://localhost:3000).

### Or with Docker

This runs Tuppence as it would run on a server:

```sh
docker build -t tuppence .
docker run -d -p 3000:3000 -v tuppence_storage:/rails/storage \
  -e SECRET_KEY_BASE=$(openssl rand -hex 64) --name tuppence tuppence
```

Your database is in the `tuppence_storage` volume, so it's still there when you replace the container.

## Settings

Settings are environment variables. [`.env.example`](.env.example) explains each one, and they all have a default except `SECRET_KEY_BASE`, which you need in production.

| Setting              | What it's for                               | Default     |
| -------------------- | ------------------------------------------- | ----------- |
| `TUPPENCE_HOST`      | The only address Tuppence answers to        | `localhost` |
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
