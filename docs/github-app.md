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

## 3. Give the sandbox the credentials

Put the three values in a directory on your machine, named after the repository's directory:

```bash
d=~/.local/share/agent-sandbox/github-app/my-repo
mkdir -p "$d" && chmod 700 "$d"
printf '%s' 123456 > "$d/app-id"
printf '%s' 7654321 > "$d/installation-id"
install -m 600 ~/Downloads/your-app.private-key.pem "$d/private-key.pem"
```

That is all; `agent-sandbox` finds the directory by the repository's name. The directory is never mounted into the VM. The private key
is stored unencrypted and readable only by you, as an SSH key is; delete the downloaded `.pem`.

## Limiting and rotating

- The token only reaches `GITHUB_REPOS`, and only what the App's permissions allow. Install the App on fewer repositories to narrow it.
- To rotate, generate a new private key on the App page, replace `private-key.pem` and delete the old key there.
- A `401` or `403` from `push-signed` or `git push` means the token was not swapped in or the App lacks write access to that repository.

## Side note: keep the credentials encrypted with sops

If you would rather have the credentials encrypted at rest, or versioned with the project, [`sops`](https://github.com/getsops/sops)
with an [age](https://github.com/FiloSottile/age) key works too. `age` is in the Fedora repositories; `sops` is not, so take the
release binary from its [release page](https://github.com/getsops/sops/releases) and check its checksum.

```bash
mkdir -p ~/.config/sops/age
age-keygen -o ~/.config/sops/age/keys.txt        # sops looks for the key here
mkdir -p secrets
cat > secrets/github-app.enc.yaml <<EOF
data:
  app-id: $(printf '%s' 123456 | base64 -w0)
  installation-id: $(printf '%s' 7654321 | base64 -w0)
  private-key.pem: $(base64 -w0 < ~/Downloads/your-app.private-key.pem)
EOF
sops --encrypt --age "$(age-keygen -y ~/.config/sops/age/keys.txt)" --in-place secrets/github-app.enc.yaml
```

Do not commit the file before that last command has run. Check that it decrypts (this prints the App ID), then set
`GITHUB_APP_SOPS=secrets/github-app.enc.yaml` in `.agent-sandbox/config.env`; it takes precedence over the directory above. The file
must be inside the repository, and can be committed or kept out of git with `.git/info/exclude`.

```bash
sops --decrypt --extract '["data"]["app-id"]' secrets/github-app.enc.yaml | base64 -d
```
