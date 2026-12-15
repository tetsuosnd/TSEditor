const tex = String.raw
module.exports = {
  japanese: {name:'main.tex', text:tex`\documentclass[a4paper,11pt]{ltjsarticle}
\usepackage{amsmath,amssymb,graphicx}

\title{論文タイトル}
\author{著者名}
\date{\today}

\begin{document}
\maketitle

\begin{abstract}
ここに概要を書きます。
\end{abstract}

\section{はじめに}
ここから本文を書きます。

\section{まとめ}

\end{document}
`},
  english: {name:'main.tex', text:tex`\documentclass[a4paper,11pt]{article}
\usepackage{amsmath,amssymb,graphicx}

\title{Paper Title}
\author{Author Name}
\date{\today}

\begin{document}
\maketitle

\begin{abstract}
Write your abstract here.
\end{abstract}

\section{Introduction}
Start writing here.

\section{Conclusion}

\end{document}
`},
  beamer: {name:'slides.tex', text:tex`\documentclass[aspectratio=169]{beamer}
\usepackage{luatexja}
\renewcommand{\kanjifamilydefault}{\gtdefault}
\usetheme{Madrid}
\setbeamertemplate{navigation symbols}{}

\title{発表タイトル}
\author{発表者名}
\date{\today}

\begin{document}
\begin{frame}
  \titlepage
\end{frame}

\begin{frame}{はじめに}
  \begin{itemize}
    \item 研究の背景
    \item 目的
  \end{itemize}
\end{frame}
\end{document}
`},
  julia: {name:'main.jl', text:'# %% 準備\nusing Statistics\n\nx = 1:10\n\n# %% 計算\nmean(x)\n'},
  text: {name:'untitled.txt', text:''}
}
