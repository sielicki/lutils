;; SPDX-License-Identifier: Apache-2.0
;; Evaluate the rendered package without a daemon or any release downloads.
(use-modules (guix packages) (guix gexp))
(define recipe (primitive-load (cadr (command-line))))
(unless (and (package? recipe)
             (string=? (package-version recipe) "1.2.3")
             (string=? (origin-uri (package-source recipe))
                       "https://github.com/sielicki/lutils/releases/download/v1.2.3/lutils-1.2.3-linux-x86_64.tar.zst")
             (pair? (package-arguments recipe)))
  (error "Invalid release package" recipe))
