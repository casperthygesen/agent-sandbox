# kubectl (optional)

Most projects need nothing here. If Claude should be able to read a cluster, give it a kubeconfig:

1. Write the file `~/.local/share/agent-sandbox/files/<repository name>/kubeconfig`. The directory is created on first run with
   mode 0700 and is mounted read-only in the VM; `KUBECONFIG` points at the file.
2. Add the API server's host to `EXTRA_DOMAINS` in `.agent-sandbox/config.env`: `kubectl` goes through the proxy like everything else.
3. Install `kubectl` through the project's `mise.toml`; the image does not include it.

Things to get right:

- **The agent can read the file.** Make the credential short-lived and read-only, and check what it can do before starting, for example
  `kubectl --kubeconfig <file> auth can-i get secrets -A` must say `no`.
- **A kubeconfig that pins the server's CA will fail**, because the proxy re-signs the connection with its own CA. An endpoint with a
  publicly trusted certificate verifies against the CA bundle the entrypoint sets up.
- How to create the credential depends on your cluster: it is not part of this tool.
