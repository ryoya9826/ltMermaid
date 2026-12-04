# Development files

This directory holds files for developing `mermaid.sty` and `ltmermaid.sty`. They are not part of the CTAN package, which consists of the files at the top of the repository.

Run every command from the top of the repository.

## Tests

```bash
make -C dev test
```

The tests compile small documents with each engine (pdfLaTeX, XeLaTeX, LuaLaTeX, LaTeX + dvipdfmx, upLaTeX + dvipdfmx, and `ltmermaid` with LuaLaTeX), with and without `-output-directory`, in directories whose names contain only ASCII letters, a space and `_`, or Japanese. They check that:

- each document compiles twice and its three diagrams are produced;
- the second run does not render the diagrams again;
- `-output-directory` does not create `mermaid/` in the working directory;
- `-f` is passed only for Mermaid CLI 8 to 11, and `\MermaidPdfFit` and `\MermaidNoPdfFit` work;
- changing one diagram renders only that diagram, and changing `\MermaidRendererOptions` renders all of them;
- a failing renderer stops the compilation with an error.

By default, the tests use a fake renderer (`tests/fake-mmdc`) instead of the Mermaid CLI, so they need neither Node.js nor Chromium, and they give the same result every time. They need a TeX Live installation with the engines above, `dvipdfmx`, `kpsewhich`, `texlua` and `extractbb`.

To run the first group of checks with a real renderer, set `RENDERER`:

```bash
make -C dev test RENDERER=mmdc
```

```bash
make -C dev test RENDERER="npx -y @mermaid-js/mermaid-cli@12"
```

Set `KEEP=1` to keep the temporary directory with the test documents and logs.

## Documentation

```bash
make -C dev build
```

This builds `ltmermaid-doc.pdf` and `mermaid-doc.pdf`. Build the Japanese documentation with LuaLaTeX (`ltmermaid-doc-ja.tex`) and with upLaTeX + dvipdfmx (`mermaid-doc-ja.tex`).
