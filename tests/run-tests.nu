#!/usr/bin/env nu

# Discover and run every *_test.nu file in the tests directory.
let repo_root = ($env.FILE_PWD | path dirname)
cd $repo_root

let test_files = (glob "tests/**/*_test.nu" | sort)

if ($test_files | is-empty) {
    print "No *_test.nu files found."
    exit 1
}

mut failures = 0

for file in $test_files {
    let result = (^nu $file | complete)

    if $result.exit_code == 0 {
        print $"PASS  ($file)"
    } else {
        $failures += 1
        print $"FAIL  ($file)"
        let err = ($result.stderr | str trim)
        if not ($err | is-empty) {
            print $err
        }
    }
}

print $"($test_files | length) test files; ($failures) failed."
if $failures > 0 {
    exit 1
}
