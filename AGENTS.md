# Repository instructions

- Create and maintain a compact `.local/CHECKPOINT.md` whenever work is in progress.
- Use British English in documentation and user-facing output.
- Do not use em dashes.
- Verify current upstream versions and official documentation before technical choices.
- Keep the Bash and PowerShell wrappers behaviourally equivalent.
- Resolve interpreters rather than assuming PATH. Git for Windows' default install leaves `bash.exe` off PATH, and `doctor` must report the resolved path or fail with a remedy.
- Bind every published host port explicitly to `127.0.0.1`, inside 8300-8399.
- Never remove a Docker resource unless it carries exactly `cloudsprocket.lab=observability`.
- An `opl` project or `opl-` name may be an additional guard, never an ownership substitute.
- Never run an unfiltered Docker prune or remove an unlabelled resource.
- The safety smoke may remove only the unlabelled decoys it successfully created in that run, using their exact recorded IDs or run-unique names.
- Treat official upstream images and BuildKit cache as shared dependencies that reset leaves untouched.
- Alloy only for log collection. Promtail reached end of life on 2 March 2026 and must never be reintroduced.
- Checks must assert against the running system, not against configuration files. A check that reads config can pass while the system is broken.
- Match ports and identifiers exactly, never as substrings.
- Keep `.local/`, agent files, credentials and secrets out of commits.
- Stage public files explicitly, and do not merge or deploy without Ali's personal test and approval.
