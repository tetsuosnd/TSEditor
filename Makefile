INSTALL_DIR ?= $(HOME)/Applications
export INSTALL_DIR

.PHONY: build install test test-kernel test-markdown test-assist test-tex
build:
	./build.command

test:
	./test.command

test-kernel:
	"$${TSE_PYTHON:-$$HOME/.venvs/jupyter/bin/python}" Tests/test_kernel.py

test-markdown:
	@mkdir -p build/modules
	@ditto Resources/Markdown build/Markdown
	@ditto Resources/Completion build/Completion
	DEVELOPER_DIR="$${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" xcrun swiftc \
	  -whole-module-optimization -D MARKDOWN_TESTS -module-cache-path build/modules Sources/*.swift Tests/MarkdownTests.swift -o build/markdown-tests
	build/markdown-tests

test-assist:
	@mkdir -p build/modules
	@ditto Resources/Completion build/Completion
	DEVELOPER_DIR="$${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" xcrun swiftc \
	  -whole-module-optimization -D ASSIST_TESTS -module-cache-path build/modules Sources/*.swift Tests/AssistTests.swift -o build/assist-tests
	build/assist-tests

test-tex:
	@mkdir -p build/modules build/texcache
	DEVELOPER_DIR="$${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" xcrun swiftc \
	  -whole-module-optimization -D TEX_TESTS -module-cache-path build/modules Sources/*.swift Tests/TeXTests.swift Tests/ProjectTests.swift -o build/tex-tests
	TEXMFVAR="$(CURDIR)/build/texcache" build/tex-tests

install: build
	@set -eu; \
	dir="$${INSTALL_DIR:?Set INSTALL_DIR to an absolute path}"; \
	case "$$dir" in /*) ;; *) echo "INSTALL_DIR must be an absolute path" >&2; exit 1;; esac; \
	dest="$$dir/TSEditor.app"; \
	mkdir -p "$$dir"; \
	if [ -L "$$dest" ] || { [ -e "$$dest" ] && [ "$$(plutil -extract CFBundleIdentifier raw "$$dest/Contents/Info.plist" 2>/dev/null || true)" != com.tetsuosnd.tseditor.native ]; }; then \
	  echo "Refusing to replace unrelated app or symlink: $$dest" >&2; exit 1; \
	fi; \
	stage=$$(mktemp -d "$$dir/.TSEditor.XXXXXXXX"); \
	trap 'if [ -d "$$stage/previous.app" ]; then if [ ! -e "$$dest" ]; then mv "$$stage/previous.app" "$$dest"; else echo "Backup: $$stage/previous.app" >&2; fi; else rm -rf "$$stage"; fi' EXIT; \
	ditto --norsrc --noextattr build/Build/Products/Release/TSEditor.app "$$stage/TSEditor.app"; \
	codesign --verify --deep "$$stage/TSEditor.app"; \
	if [ -d "$$dest" ]; then mv "$$dest" "$$stage/previous.app"; fi; \
	mv "$$stage/TSEditor.app" "$$dest"; \
	rm -rf "$$stage/previous.app"; \
	echo "Installed: $$dest"
