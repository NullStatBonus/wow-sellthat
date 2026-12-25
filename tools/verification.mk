# Full verification is an explicit, end-of-work action. Keep evidence outside packages.
.PHONY: verify-release verify-status
verify-release verify-status:
	@set -eu; \
	case "$${MAKEFLAGS%% *}" in -*|*=*) ;; *[int]*) echo "Verification requires normal make flags" >&2; exit 1;; esac; \
	record=$$(git rev-parse --git-path verified-release); \
	head=$$(git rev-parse --verify HEAD); \
	clean() { \
		state=$$(git status --porcelain --untracked-files=normal) || exit 1; \
		if test -n "$$state" || test "$$(git rev-parse HEAD)" != "$$head"; then \
			echo "Commit changed or working tree dirty. Verify the finished commit." >&2; exit 1; \
		fi; \
	}; \
	clean; \
	if test "$@" = verify-release; then \
		printf 'pending %s\n' "$$head" > "$$record"; \
		make -j1 ci test-full; \
		clean; \
		printf 'passed %s %s\n' "$$head" "$$(date -u +%FT%TZ)" > "$$record"; \
	fi; \
	if ! test -f "$$record" || ! grep -q "^passed $$head " "$$record"; then \
		echo "No complete local verification for $$head" >&2; exit 1; \
	fi; \
	cat "$$record"
