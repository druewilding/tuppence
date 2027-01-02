# Backups

Tuppence can copy its database to storage somewhere else every night, so that losing your server doesn't lose your data. Backups are off until you set them up.

- **They're encrypted before they leave your server.** Your server only has a public key, which locks. The secret key, which opens them, stays with you, so neither the storage company nor someone who broke into your server can read them.
- **They're kept for 90 days.** The storage locks each one for that long, so nobody who gets into your server can delete them, and clears out old ones by itself.
- **They're made at about three in the morning,** in your time zone. If one fails, Tuppence tries again every hour, and says so on its home page.

**If you lose your secret key, nobody can open your backups.** Keep it in at least two safe places, and not on the server.

There are steps here for two storage companies:

- **[Amazon S3](https://aws.amazon.com/s3/)** takes longer to set up, but you decide exactly what Tuppence's key can do. There's a small charge for what you store, and Tuppence's backups are tiny.
- **[Backblaze B2](https://www.backblaze.com/cloud-storage)** is simpler, and the first 10 GB is free.

Any other storage that works like Amazon S3 should do, as long as it can lock files and delete old ones by itself. Choose a different company from the one that has your server, so that losing one account doesn't lose both.

## 1. Make your keys

On your own computer, install [age](https://github.com/FiloSottile/age) 1.4 or later. On a Mac, that's `brew install age`. Then, outside the `tuppence` folder:

```sh
age-keygen -o tuppence-backup-key.txt
```

Save everything in that file in your password manager, and somewhere else that's safe. This prints the public key, which you'll need in step 4. It's about 2,000 characters long:

```sh
age-keygen -y tuppence-backup-key.txt
```

## 2. Make somewhere to keep them

### With Amazon S3

Turn on two-factor sign-in for your AWS account first, if you haven't. If the account is on AWS's free plan, upgrade it, since AWS closes those accounts when the plan runs out.

In the [S3 console](https://console.aws.amazon.com/s3/), choose your region at the top, such as Europe (Stockholm) `eu-north-1`. Then choose **Create bucket**:

- **Bucket type:** General purpose
- **Bucket name:** anything that nobody else has used
- **Block all public access:** leave it on
- **Bucket Versioning:** Enable
- **Advanced settings → Object Lock:** Enable, and confirm that you understand

Leave everything else as it is. Once it's made, and before the first backup, open the bucket:

1. On the **Properties** tab, find **Object Lock** and choose **Edit**. Enable **Default retention**, choose **Compliance mode** and set it to 90 days. Without this, files aren't locked. With it, nobody can delete a backup early, including you: the only way is to close the AWS account.
2. On the **Management** tab, choose **Create lifecycle rule**. Call it `Delete old backups`, apply it to all objects in the bucket, and tick these two actions:
   - **Expire current versions of objects:** 90 days after object creation
   - **Permanently delete noncurrent versions of objects:** 1 day after objects become noncurrent
3. Create a second lifecycle rule called `Tidy up`, for all objects too, with only **Delete expired object delete markers**. Deleting a file leaves a tiny marker behind, and this clears those away.

### With Backblaze B2

Create a Backblaze B2 account. **You choose where your data is stored when you sign up, and can't change it later.** For the EU, that's EU Central. Turn on two-factor sign-in too.

Then, under **Buckets**, choose **Create a Bucket**:

- **Name:** anything that nobody else has used
- **Files are:** Private
- **Object Lock:** Enable

Once it's made, and before the first backup:

1. Open the bucket's **Object Lock** settings and set the default to 90 days. Without this, files aren't locked.
2. Open **Lifecycle Settings**, choose custom rules, and leave the file path empty. Set `daysFromUploadingToHiding` to 90 and `daysFromHidingToDeleting` to 1.

Copy the bucket's **Endpoint**, which looks like `s3.eu-central-003.backblazeb2.com`.

## 3. Make a key for Tuppence

### With Amazon S3

This makes a user that can add files to your bucket and do nothing else. In the [IAM console](https://console.aws.amazon.com/iam/):

1. Under **Policies**, choose **Create policy**, then **JSON**. Replace what's there with this, using your bucket's name and keeping the `/*`:

   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       {
         "Effect": "Allow",
         "Action": "s3:PutObject",
         "Resource": "arn:aws:s3:::example-tuppence-backups/*"
       }
     ]
   }
   ```

   Choose **Next**, call it `tuppence-add-backups` and create it.
2. Under **Users**, create a user called `tuppence-backups`. It doesn't need access to the console. For its permissions, attach the policy you just made, and nothing else.
3. Open the user, and under **Security credentials** choose **Create access key**. If it asks what the key is for, choose **Other**.

AWS shows the secret access key once, so copy it now, along with the access key ID. Never use an access key for your main account (the root user) here.

### With Backblaze B2

Under **Application Keys**, choose **Add a New Application Key**. Allow access to only the bucket you just made, and choose **Write Only**. Don't use your account's master key.

Backblaze shows the `applicationKey` once, so copy it now, along with the `keyID`.

## 4. Fill in your settings

In `.env`:

```sh
TUPPENCE_BACKUP_PUBLIC_KEY=age1pq1...
TUPPENCE_BACKUP_ENDPOINT=https://s3.eu-north-1.amazonaws.com
TUPPENCE_BACKUP_BUCKET=example-tuppence-backups
TUPPENCE_BACKUP_STORAGE_KEY_ID=...
TUPPENCE_BACKUP_STORAGE_SECRET=...
```

|                                  | Amazon S3                                             | Backblaze B2                                        |
| -------------------------------- | ----------------------------------------------------- | --------------------------------------------------- |
| `TUPPENCE_BACKUP_ENDPOINT`       | `https://s3.eu-north-1.amazonaws.com`, with your region | your bucket's endpoint, with `https://` in front |
| `TUPPENCE_BACKUP_STORAGE_KEY_ID` | the access key ID                                     | the `keyID`                                         |
| `TUPPENCE_BACKUP_STORAGE_SECRET` | the secret access key                                 | the `applicationKey`                                |

Don't put quotes or spaces around the values. The public key is long, so you can let your terminal add it instead. From the `tuppence` folder, with the right path to your key file:

```sh
printf '\nTUPPENCE_BACKUP_PUBLIC_KEY=%s\n' "$(age-keygen -y ~/tuppence-backup-key.txt)" >> .env
```

**Changing `.env` does nothing to your live Tuppence until you deploy.** The file stays on your computer: `bin/kamal deploy` reads the settings from it and starts Tuppence on the server with them. Git ignores `.env`, so keep a copy in your password manager too.

Deploy, then make the first backup without waiting for the night:

```sh
bin/kamal deploy
bin/kamal backup
```

It should say "Backed up as", with the file's name. The Backups page in Tuppence shows it too, and has a button that does the same.

## 5. Check that you can open one

A backup you've never opened might not be one. Sign in to your storage's website, find the file in your bucket and download it. Then, with its name in place of this one:

```sh
age -d -i tuppence-backup-key.txt -o restored.sqlite3 tuppence-2027-01-02-030700-v1.4.0-a1b2c3.sqlite3.age
sqlite3 restored.sqlite3 "PRAGMA integrity_check; SELECT count(*) FROM users;"
```

It should print `ok`, then `1`, since you're Tuppence's one user.

Then delete `restored.sqlite3`, which anyone can read, and `tuppence-backup-key.txt`, once you're sure you have it saved elsewhere. Do this check again every few months.

## Getting your data back

If you've lost the server, first follow [Hosting your own Tuppence](SELF_HOSTING.md) up to and including step 5, with the same `TUPPENCE_HOST`, so that your passkeys still work. Don't claim the new copy.

Use the newest release of Tuppence, which brings an older backup up to date when it starts. An older version may not work with a newer backup. The backup's name says which release it was made with, such as `v1.4.0`, but if you'd deployed something newer than that release, or gone back to an older one, it may need a newer version than it says. Backups from before 1.4.0 don't have a version in their name.

1. Download the backup you want and open it, as in step 5 above. Go on only if it says `ok`.
2. Stop Tuppence:

   ```sh
   bin/kamal app stop
   ```

3. Put the database on the server, with your server's address in place of this one. Whatever was there is moved to a folder called `before-restore`, replacing anything already in it:

   ```sh
   ssh root@203.0.113.10 "docker run --rm -i -v tuppence_storage:/storage alpine sh -c '
     cd /storage && mkdir -p before-restore &&
     (mv -f production.sqlite3* before-restore/ 2>/dev/null || true) &&
     cat > production.sqlite3 && chown -R 1000:1000 production.sqlite3 before-restore'" < restored.sqlite3
   ```

4. Start it again:

   ```sh
   bin/kamal deploy
   ```

   Use this rather than `bin/kamal app start`, which fails if your copy of the code has changed since you last deployed.

Sign in with your passkey and check that everything's there. Anything from after the backup is gone, and you may have to connect your AI apps again.

**Whatever you've removed since the backup is back too,** and that includes ways in. If you'd removed a passkey, signed a browser out or disconnected an app, such as after losing your phone, do it again on the Security and AI apps pages. Then replace your recovery codes, since any you'd used or replaced since the backup work again.
