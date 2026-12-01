# The GitHub App

The sandbox pushes with a short-lived token minted from a GitHub App that you own, limited to the repositories you name. The token
stays on the host and in the proxy; the VM only has a placeholder. Commits are published as the App's bot (see
[how-it-works.md](how-it-works.md)). Creating the App takes about ten minutes.

## 1. Create the App

GitHub, *Settings, Developer settings, GitHub Apps, New GitHub App*:

- **Name:** anything unique. Commits will show as `<name>[bot]`.
- **Homepage URL:** any URL.
- **Webhook:** untick *Active*.
- **Repository permissions:** *Contents* and *Pull requests*: **Read and write**. *Metadata* stays read-only. Add *Workflows*:
  read and write only if Claude may change `.github/workflows` (GitHub refuses such pushes otherwise), and *Actions* or *Checks*:
  read-only if it should read CI results.
- **Where can this App be installed:** only on this account.

Create it, then note the **App ID** at the top of its page and, under *Private keys*, **Generate a private key**: a `.pem` file
is downloaded.

## 2. Install it on the repositories

On the App's page, *Install App*, then *Only select repositories* and pick the ones Claude will work on. Afterwards the address bar
reads `https://github.com/settings/installations/<number>`: that number is the **installation ID**.

## 3. Make an age key

`sops` encrypts the secret with an age key that stays on your machine (the default place `sops` looks):

```bash
mkdir -p ~/.config/sops/age
age-keygen -o ~/.config/sops/age/keys.txt
```

## 4. Create the encrypted secret

In the repository, with your three values. Do not commit the file before the last command has encrypted it:

```bash
mkdir -p secrets
cat > secrets/github-app.enc.yaml <<EOF
data:
  app-id: $(printf '%s' 123456 | base64 -w0)
  installation-id: $(printf '%s' 7654321 | base64 -w0)
  private-key.pem: $(base64 -w0 < ~/Downloads/your-app.private-key.pem)
EOF
sops --encrypt --age "$(age-keygen -y ~/.config/sops/age/keys.txt)" --in-place secrets/github-app.enc.yaml
```

Check that it decrypts; this prints the App ID:

```bash
sops --decrypt --extract '["data"]["app-id"]' secrets/github-app.enc.yaml | base64 -d
```

Delete the downloaded `.pem`. The encrypted file can be committed, or kept out of git with `.git/info/exclude`: either way it is only
useful with your age key. Point `GITHUB_APP_SOPS` at it in `.agent-sandbox/config.env` ([setup.md](setup.md)).

## Limiting and rotating

- The token only reaches `GITHUB_REPOS`, and only what the App's permissions allow. Install the App on fewer repositories to narrow it.
- To rotate, generate a new private key on the App page, rebuild the file from step 4 and delete the old key there.
- A `401` or `403` from `push-signed` or `git push` means the token was not swapped in or the App lacks write access to that repository.
