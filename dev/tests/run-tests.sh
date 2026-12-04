#!/bin/bash
# mermaid.sty と ltmermaid.sty のテスト。
# リポジトリの top で make -C dev test、または bash dev/tests/run-tests.sh として実行する。
#
#   RENDERER=<command>  本物の描画エンジンで、基本の組み合わせだけを実行する（例：RENDERER=mmdc）
#   KEEP=1              作業用の一時フォルダを消さずに残す
#   PKGDIR=<dir>        テストする .sty の場所（既定はリポジトリの top）
#
# 既定では、偽の描画エンジン（fake-mmdc）を mmdc という名前で PATH の先頭に置いて実行する。
# Chromium も Mermaid CLI も要らず、結果は毎回同じになる。

set -u
here=$(cd "$(dirname "$0")" && pwd)
top=${PKGDIR:-$(cd "$here/../.." && pwd)}
renderer=${RENDERER:-}

for cmd in pdflatex xelatex lualatex latex uplatex dvipdfmx kpsewhich texlua extractbb; do
  command -v "$cmd" > /dev/null || { echo "error: command not found: $cmd" >&2; exit 2; }
done

work=$(mktemp -d "${TMPDIR:-/tmp}/ltmermaid-tests.XXXXXX")
if [ "${KEEP:-0}" = 1 ]; then
  echo "work directory: $work"
else
  trap 'rm -rf "$work"' EXIT
fi
export TEXINPUTS="$top:"

if [ -z "$renderer" ]; then
  mkdir -p "$work/bin"
  cp "$here/fake-mmdc" "$work/bin/mmdc"
  chmod +x "$work/bin/mmdc"
  export PATH="$work/bin:$PATH"
  # 偽の描画エンジンが書き出す1ページの PDF
  (
    cd "$work" &&
    printf '%s\n' '\documentclass{article}' '\pagestyle{empty}' '\begin{document}diagram\end{document}' > fig.tex &&
    pdflatex -interaction=nonstopmode fig.tex > /dev/null 2>&1
  ) || { echo "error: could not make the PDF for the fake renderer" >&2; exit 2; }
  export FAKE_MMDC_PDF="$work/fig.pdf"
  echo "renderer: fake-mmdc (dev/tests/fake-mmdc)"
else
  echo "renderer: $renderer"
fi
echo "packages: $top"

pass=0
fail=0
ok() { pass=$((pass + 1)); echo "PASS $1"; }
ng() { fail=$((fail + 1)); echo "FAIL $1: $2"; }

# テスト文書を作る。<フォルダ> <パッケージ> <エンジン> [プリアンブルに足す行]
make_doc() {
  local dir=$1 pkg=$2 eng=$3 extra=${4:-} classopt= pkgopt=
  case $eng in latex|uplatex) classopt='[dvipdfmx]' ;; esac
  [ -n "$renderer" ] && pkgopt="[Renderer={$renderer}]"
  mkdir -p "$dir"
  cp "$here/diagram-001.mmd" "$dir/"
  {
    printf '%s\n' "\\documentclass$classopt{article}" "\\usepackage$pkgopt{$pkg}"
    [ -n "$extra" ] && printf '%s\n' "$extra"
    printf '%s\n' '\begin{document}' \
      '\begin{mermaid}' 'graph LR' '  A --> B' '\end{mermaid}' \
      '\mermaidfile{diagram-001.mmd}' \
      '\begin{mermaid}[width=3cm]' 'graph LR' '  C --> D' '\end{mermaid}' \
      '\end{document}'
  } > "$dir/t.tex"
}

# テスト文書をコンパイルする。<フォルダ> <エンジン> [出力ディレクトリ]
compile() {
  local dir=$1 eng=$2 od=${3:-} out=.
  local args=(-shell-escape -interaction=nonstopmode -halt-on-error)
  if [ -n "$od" ]; then
    mkdir -p "$dir/$od"
    args+=("-output-directory=$od")
    out=$od
  fi
  (cd "$dir" && "$eng" "${args[@]}" t.tex >> run.log 2>&1) || return 1
  case $eng in
    latex|uplatex) (cd "$dir" && dvipdfmx -o "$out/t.pdf" "$out/t.dvi" >> run.log 2>&1) || return 1 ;;
  esac
}

# 描画エンジンが呼ばれた回数（偽の描画エンジンの記録の行数）
calls() { if [ -f "$1" ]; then wc -l < "$1" | tr -d ' '; else echo 0; fi; }

# 文書の中身を書き換える（sed -i は macOS と GNU で書き方が違うので使わない）
replace() { local f=$1 from=$2 to=$3; sed "s/$from/$to/" "$f" > "$f.new" && mv "$f.new" "$f"; }

engines=("mermaid pdflatex" "mermaid xelatex" "mermaid lualatex" "mermaid latex" "mermaid uplatex" "ltmermaid lualatex")

# --- 基本の組み合わせ：エンジン × 出力先 × フォルダ名 --------------------------------
for name in w "my dir_x" "日本語"; do
  for od in "" out; do
    for pe in "${engines[@]}"; do
      pkg=${pe% *}
      eng=${pe#* }
      label="basic $pkg/$eng/${od:-workdir}/$name"
      dir="$work/basic/$pkg-$eng-${od:-workdir}/$name"
      out=${od:-.}
      make_doc "$dir" "$pkg" "$eng"
      export FAKE_MMDC_LOG="$dir/calls"
      if ! compile "$dir" "$eng" "$od"; then ng "$label" "the first run failed"; continue; fi
      c1=$(calls "$dir/calls")
      if ! compile "$dir" "$eng" "$od"; then ng "$label" "the second run failed"; continue; fi
      c2=$(calls "$dir/calls")
      figs=0
      for i in 1 2 3; do
        head -c 4 "$dir/$out/mermaid/t-mermaid-$i.pdf" 2> /dev/null | grep -q '%PDF' && figs=$((figs + 1))
      done
      skipped=$(grep -c 'renderer skipped' "$dir/$out/t.log" 2> /dev/null)
      if [ "$figs" != 3 ]; then ng "$label" "expected 3 diagrams, found $figs"
      elif [ ! -f "$dir/$out/t.pdf" ]; then ng "$label" "the document PDF was not produced"
      elif [ "${skipped:-0}" -lt 3 ]; then ng "$label" "the second run did not skip rendering"
      elif [ -z "$renderer" ] && { [ "$c1" != 3 ] || [ "$c2" != 3 ]; }; then ng "$label" "the renderer was called $c1 and $c2 times, expected 3 and 3"
      elif [ -n "$od" ] && [ -d "$dir/mermaid" ]; then ng "$label" "mermaid/ was created in the working directory"
      else ok "$label"
      fi
    done
  done
done

if [ -n "$renderer" ]; then
  echo "result: $pass passed, $fail failed (only the basic tests run with RENDERER)"
  [ "$fail" = 0 ]
  exit
fi

# --- -f（--pdfFit）の付け方 -----------------------------------------------------------
# 既定（auto）では、--version が Mermaid CLI 8〜11 を示すときだけ -f を付ける
pdffit_case() {  # <ラベル> <パッケージ> <エンジン> <版> <-f が付くか yes|no> [プリアンブル]
  local label=$1 pkg=$2 eng=$3 version=$4 expect=$5 extra=${6:-}
  local dir="$work/pdffit/$pkg-$(echo "$label" | tr -c 'A-Za-z0-9.' '_')"
  make_doc "$dir" "$pkg" "$eng" "$extra"
  export FAKE_MMDC_LOG="$dir/calls"
  if ! FAKE_MMDC_VERSION=$version compile "$dir" "$eng"; then ng "$label" "compilation failed"; return; fi
  local got=no
  grep -q -- '^-f ' "$dir/calls" && got=yes
  if [ "$got" = "$expect" ]; then ok "$label"; else ng "$label" "-f passed: $got, expected: $expect"; fi
}
for pe in "mermaid pdflatex" "ltmermaid lualatex"; do
  pkg=${pe% *}
  eng=${pe#* }
  pdffit_case "pdffit $pkg version '11.17.0'" "$pkg" "$eng" "11.17.0" yes
  pdffit_case "pdffit $pkg version '12.2.0'" "$pkg" "$eng" "12.2.0" no
  pdffit_case "pdffit $pkg version 'mmdr 0.3.1'" "$pkg" "$eng" "mmdr 0.3.1" no
  pdffit_case "pdffit $pkg version '0.11.3'" "$pkg" "$eng" "0.11.3" no
  pdffit_case "pdffit $pkg \\MermaidNoPdfFit" "$pkg" "$eng" "11.17.0" no '\MermaidNoPdfFit'
  pdffit_case "pdffit $pkg \\MermaidPdfFit" "$pkg" "$eng" "11.17.0" yes '\MermaidPdfFit'
done

# --- 変更の検知：ソースやオプションを変えたときだけ描画し直す -------------------------
for pe in "mermaid pdflatex" "ltmermaid lualatex"; do
  pkg=${pe% *}
  eng=${pe#* }
  label="rerender $pkg"
  dir="$work/rerender/$pkg"
  make_doc "$dir" "$pkg" "$eng"
  export FAKE_MMDC_LOG="$dir/calls"
  if ! compile "$dir" "$eng"; then ng "$label" "the first run failed"; continue; fi
  c0=$(calls "$dir/calls")
  replace "$dir/t.tex" 'C --> D' 'C --> E'
  if ! compile "$dir" "$eng"; then ng "$label" "the run after changing a diagram failed"; continue; fi
  c1=$(calls "$dir/calls")
  replace "$dir/t.tex" '\\begin{document}' '\\MermaidRendererOptions{-t dark}\\begin{document}'
  if ! compile "$dir" "$eng"; then ng "$label" "the run after changing the options failed"; continue; fi
  c2=$(calls "$dir/calls")
  if [ $((c1 - c0)) != 1 ]; then ng "$label" "changing one diagram rendered $((c1 - c0)) diagrams, expected 1"
  elif [ $((c2 - c1)) != 3 ]; then ng "$label" "changing the options rendered $((c2 - c1)) diagrams, expected 3"
  else ok "$label"
  fi
done

# --- 描画エンジンが失敗したとき ---------------------------------------------------------
for pe in "mermaid pdflatex" "ltmermaid lualatex"; do
  pkg=${pe% *}
  eng=${pe#* }
  label="failure $pkg"
  dir="$work/failure/$pkg"
  make_doc "$dir" "$pkg" "$eng"
  export FAKE_MMDC_LOG="$dir/calls"
  if FAKE_MMDC_FAIL=1 compile "$dir" "$eng"; then ng "$label" "compilation succeeded although the renderer failed"
  elif ! grep -q 'PDF was not produced\|renderer exited with code' "$dir/t.log"; then ng "$label" "no error message about the renderer in t.log"
  else ok "$label"
  fi
done

echo "result: $pass passed, $fail failed"
[ "$fail" = 0 ]
