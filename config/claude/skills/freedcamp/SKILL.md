---
name: freedcamp
description: Read and write the user's Freedcamp ("FC") projects through its REST API with the `fc` command - tasks, task lists, comments, backlog, board. Use whenever the user mentions Freedcamp or FC, a freedcamp.com task URL, or asks to read, create or update tasks or lists in their project tracker.
---

# Freedcamp

The user tracks project work in Freedcamp, not in markdown files. "FC" means Freedcamp. Task web URLs
(`https://freedcamp.com/view/<project_id>/tasks/panel/task/<task_id>`) need a browser login, so read
them through the API: the two numbers in the URL are the project and task IDs.

## Calling the API: `fc`

```bash
fc get PATH            # fc get /tasks/<id>
fc post PATH [JSON]    # JSON as the argument or on stdin
fc delete PATH
```

`fc` signs each request with the user's secured API key, which it reads from the keyring itself.
The key is not in the environment, and you never need it: do not look it up, print it, or build
requests with curl. Output is the JSON response, so pipe to `jq` to pick fields. On failure `fc` prints
Freedcamp's message and exits 1; "no Freedcamp credentials" means the user has to store the key (the
message says how), so stop and tell them.

`fc get` runs without a permission prompt; `fc post` and `fc delete` ask, so the user approves every
write. Say what you are about to change before you call them.

## Which project

Project and list IDs live in the project's `CLAUDE.local.md`, not here. If it names none, list the
user's projects with `fc get /projects` and ask which one, rather than guess.

## API notes, learned the hard way

- Responses wrap results: `.data.tasks`, `.data.lists`, `.data.projects`, `.data.comments`.
- Writes take a form body with one field, `data=<json>`, not a JSON body; `fc post` does this for you.
- Task lists: `GET /lists/2?project_id=<id>` (2 is the Tasks app's ID). Create one with `POST /lists/2`;
  the name field is `title`, even though responses call it `name`.
- Tasks: `GET /tasks?project_id=<id>&limit=200&offset=0`; 200 is the largest page, so raise `offset` until
  fewer come back. `GET /tasks/<id>` returns `.data.tasks[0]` with `title`, `description` (HTML),
  `description_processed`, `status_title` and comments.
- New task: `POST /tasks` with `project_id`, `task_group_id` (the list's ID), `title`, `description`.
- `priority`: 0 none, 1 low, 2 medium, 3 high.
- Descriptions and comments render as HTML: write `<p>`, `<ul><li>`, `<code>`, not markdown.
- For anything not covered here (updating or completing tasks, other apps), check the official docs at
  https://freedcamp.com/help_/tutorials/wiki/wiki_public/view/DFaab before the first write, and try a
  read first.
