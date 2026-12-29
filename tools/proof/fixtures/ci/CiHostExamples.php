<?php

declare(strict_types=1);

namespace Tests\Support\Ci;

/**
 * A proof fixture (the starter has no such file: it reads its own workflow). Used by the scenarios CX27 and RG06 only.
 * The skeleton of ci/github-actions.yml with every placeholder filled: what the contract test of the GitHub form changes one line of.
 * Keep it equal to the skeleton: the proof scenario CX27 fills the placeholders of the skeleton and compares. A GitHub expression has
 * no strict operator, so the operators are written `{is}` and `{isnt}` and built in `expand()`: the ratchet row of loose comparisons
 * does not read a YAML expression apart from code.
 */
final class CiHostExamples
{
    public const string CHECKOUT_PIN = 'actions/checkout@aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa # v7.0.1';

    public static function githubWorkflow(): string
    {
        return self::expand(<<<'YAML'
            name: Kit checks

            on:
              pull_request:
                types: [opened, synchronize, reopened, edited]
              push:
                branches: ['main', 'develop']
              schedule:
                - cron: '17 3 * * *'

            concurrency:
              group: kit-${{ github.event_name }}-${{ github.event.pull_request.number || github.sha }}
              cancel-in-progress: ${{ github.event_name {is} 'pull_request' }}

            permissions:
              contents: read

            defaults:
              run:
                shell: bash

            jobs:
              checks:
                if: github.event_name {is} 'pull_request'
                runs-on: ubuntu-24.04
                timeout-minutes: 20
                container:
                  image: php:8.4@sha256:0000000000000000000000000000000000000000000000000000000000000000
                strategy:
                  fail-fast: false
                  matrix:
                    part: [gate, static, guards, repo]
                env:
                  CHECK_BASE: ${{ github.base_ref }}
                steps:
                  - uses: actions/checkout@aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa # v7.0.1
                    with:
                      fetch-depth: 0
                  - run: composer install
                  - name: Install gitleaks
                    if: matrix.part {is} 'repo'
                    env:
                      GITLEAKS_VERSION: 8.30.1
                      GITLEAKS_SHA256: 0000000000000000000000000000000000000000000000000000000000000000
                    run: |
                      curl -sSfL -o gitleaks.tgz "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz"
                      echo "${GITLEAKS_SHA256}  gitleaks.tgz" | sha256sum -c -
                      tar -xzf gitleaks.tgz gitleaks
                      install -m 0755 gitleaks /usr/local/bin/gitleaks
                      rm gitleaks.tgz gitleaks
                  - name: Install shellcheck
                    if: matrix.part {is} 'repo'
                    env:
                      SHELLCHECK_VERSION: 0.12.0
                      SHELLCHECK_SHA256: 0000000000000000000000000000000000000000000000000000000000000000
                    run: |
                      curl -sSfL -o shellcheck.txz "https://github.com/koalaman/shellcheck/releases/download/v${SHELLCHECK_VERSION}/shellcheck-v${SHELLCHECK_VERSION}.linux.x86_64.tar.xz"
                      echo "${SHELLCHECK_SHA256}  shellcheck.txz" | sha256sum -c -
                      tar -xJf shellcheck.txz --strip-components=1 "shellcheck-v${SHELLCHECK_VERSION}/shellcheck"
                      install -m 0755 shellcheck /usr/local/bin/shellcheck
                      rm shellcheck.txz shellcheck
                  - name: Install actionlint
                    if: matrix.part {is} 'repo'
                    env:
                      ACTIONLINT_VERSION: 1.7.7
                      ACTIONLINT_SHA256: 0000000000000000000000000000000000000000000000000000000000000000
                    run: |
                      curl -sSfL -o actionlint.tgz "https://github.com/rhysd/actionlint/releases/download/v${ACTIONLINT_VERSION}/actionlint_${ACTIONLINT_VERSION}_linux_amd64.tar.gz"
                      echo "${ACTIONLINT_SHA256}  actionlint.tgz" | sha256sum -c -
                      tar -xzf actionlint.tgz actionlint
                      install -m 0755 actionlint /usr/local/bin/actionlint
                      rm actionlint.tgz actionlint
                  - run: bash scripts/checks.sh --part ${{ matrix.part }}

              checks-result:
                if: always() && github.event_name {is} 'pull_request'
                needs: [checks]
                runs-on: ubuntu-24.04
                timeout-minutes: 5
                steps:
                  - name: Every part of the checks run passed
                    env:
                      RESULT: ${{ needs.checks.result }}
                    run: test "$RESULT" = success

              checks-main:
                if: github.event_name {is} 'push'
                runs-on: ubuntu-24.04
                timeout-minutes: 20
                container:
                  image: php:8.4@sha256:0000000000000000000000000000000000000000000000000000000000000000
                strategy:
                  fail-fast: false
                  matrix:
                    part: [gate, static, guards, repo]
                steps:
                  - uses: actions/checkout@aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa # v7.0.1
                    with:
                      fetch-depth: 0
                  - run: composer install
                  - name: Install shellcheck
                    if: matrix.part {is} 'repo'
                    env:
                      SHELLCHECK_VERSION: 0.12.0
                      SHELLCHECK_SHA256: 0000000000000000000000000000000000000000000000000000000000000000
                    run: |
                      curl -sSfL -o shellcheck.txz "https://github.com/koalaman/shellcheck/releases/download/v${SHELLCHECK_VERSION}/shellcheck-v${SHELLCHECK_VERSION}.linux.x86_64.tar.xz"
                      echo "${SHELLCHECK_SHA256}  shellcheck.txz" | sha256sum -c -
                      tar -xJf shellcheck.txz --strip-components=1 "shellcheck-v${SHELLCHECK_VERSION}/shellcheck"
                      install -m 0755 shellcheck /usr/local/bin/shellcheck
                      rm shellcheck.txz shellcheck
                  - name: Install actionlint
                    if: matrix.part {is} 'repo'
                    env:
                      ACTIONLINT_VERSION: 1.7.7
                      ACTIONLINT_SHA256: 0000000000000000000000000000000000000000000000000000000000000000
                    run: |
                      curl -sSfL -o actionlint.tgz "https://github.com/rhysd/actionlint/releases/download/v${ACTIONLINT_VERSION}/actionlint_${ACTIONLINT_VERSION}_linux_amd64.tar.gz"
                      echo "${ACTIONLINT_SHA256}  actionlint.tgz" | sha256sum -c -
                      tar -xzf actionlint.tgz actionlint
                      install -m 0755 actionlint /usr/local/bin/actionlint
                      rm actionlint.tgz actionlint
                  - run: bash scripts/checks.sh --main --part ${{ matrix.part }}

              backend-tests:
                if: github.event_name {isnt} 'schedule'
                runs-on: ubuntu-24.04
                timeout-minutes: 20
                container:
                  image: php:8.4@sha256:0000000000000000000000000000000000000000000000000000000000000000
                env:
                  CHECK_BASE: ${{ github.base_ref }}
                  DB_HOST: database
                services:
                  database:
                    image: postgres:17
                    env:
                      POSTGRES_PASSWORD: ci
                    options: >-
                      --health-cmd "pg_isready -h 127.0.0.1 -U postgres"
                      --health-interval 5s --health-timeout 5s --health-retries 12
                steps:
                  - uses: actions/checkout@aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa # v7.0.1
                    with:
                      fetch-depth: 0
                  - run: composer install
                  - run: composer test:unit
                  - run: bash scripts/checks.sh --coverage coverage/clover.xml

              frontend-tests:
                if: github.event_name {isnt} 'schedule'
                runs-on: ubuntu-24.04
                timeout-minutes: 20
                container:
                  image: php:8.4@sha256:0000000000000000000000000000000000000000000000000000000000000000
                steps:
                  - uses: actions/checkout@aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa # v7.0.1
                    with:
                      fetch-depth: 0
                  - run: composer install
                  - run: npm test

              smoke:
                if: github.event_name {isnt} 'schedule'
                runs-on: ubuntu-24.04
                timeout-minutes: 20
                container:
                  image: php:8.4@sha256:0000000000000000000000000000000000000000000000000000000000000000
                env:
                  DB_HOST: database
                services:
                  database:
                    image: postgres:17
                    env:
                      POSTGRES_PASSWORD: ci
                    options: >-
                      --health-cmd "pg_isready -h 127.0.0.1 -U postgres"
                      --health-interval 5s --health-timeout 5s --health-retries 12
                steps:
                  - uses: actions/checkout@aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa # v7.0.1
                    with:
                      fetch-depth: 0
                  - run: composer install
                  - run: php artisan serve --env=ci &
                  - run: npx playwright test

              release-build:
                if: github.event_name {is} 'pull_request'
                runs-on: ubuntu-24.04
                timeout-minutes: 20
                container:
                  image: php:8.4@sha256:0000000000000000000000000000000000000000000000000000000000000000
                steps:
                  - uses: actions/checkout@aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa # v7.0.1
                    with:
                      fetch-depth: 0
                  - run: bash scripts/release-build.sh

              scheduled:
                if: github.event_name {is} 'schedule'
                runs-on: ubuntu-24.04
                timeout-minutes: 20
                container:
                  image: php:8.4@sha256:0000000000000000000000000000000000000000000000000000000000000000
                permissions:
                  contents: read
                  actions: read
                env:
                  GH_TOKEN: ${{ github.token }}
                  GH_REPO: ${{ github.repository }}
                  DB_HOST: database
                services:
                  database:
                    image: postgres:17
                    env:
                      POSTGRES_PASSWORD: ci
                    options: >-
                      --health-cmd "pg_isready -h 127.0.0.1 -U postgres"
                      --health-interval 5s --health-timeout 5s --health-retries 12
                steps:
                  - uses: actions/checkout@aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa # v7.0.1
                    with:
                      fetch-depth: 0
                  - run: composer install
                  - name: Install gh
                    env:
                      GH_VERSION: 2.106.0
                      GH_SHA256: 0000000000000000000000000000000000000000000000000000000000000000
                    run: |
                      command -v gh > /dev/null && exit 0
                      curl -sSfL -o gh.tgz "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_amd64.tar.gz"
                      echo "${GH_SHA256}  gh.tgz" | sha256sum -c -
                      tar -xzf gh.tgz --strip-components=2 "gh_${GH_VERSION}_linux_amd64/bin/gh"
                      install -m 0755 gh /usr/local/bin/gh
                      rm gh.tgz gh
                  - run: bash scripts/checks.sh --scheduled
                  - run: bash scripts/mutation.sh
            YAML . "\n");
    }

    private static function expand(string $yaml): string
    {
        return str_replace(['{is}', '{isnt}'], ['=' . '=', '!' . '='], $yaml);
    }
}
