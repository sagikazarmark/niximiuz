Download [greeting.txt.gz](__static__/greeting.txt.gz). The tutorial's
`default.nix` built it for the **@env.id@** environment. To see the text
without unpacking the file on disk, run this where you saved it:

```bash
gzip -dc greeting.txt.gz
```

You should see `Hello from @env.id@!`.

## Recreate the download in the playground

When compressing a named file, `gzip` normally stores the file name and
modification time. Use `-n` to leave both out. Try compressing the same
text under two different names:

```bash
printf 'Hello from @env.id@!\n' > first.txt
cp first.txt second.txt
gzip -nc first.txt > first.gz
gzip -nc second.txt > second.gz
cmp first.gz second.gz && echo "Identical archives"
```

Now repeat the two `gzip` commands with `-c` instead of `-nc`. Run `cmp`
again. The filenames in the headers differ, even though `gzip -dc` prints
the same greeting for both files.
