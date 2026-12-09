#!/usr/bin/env nu

use _assert.nu *
use ../utilities/example.nu *

assert-equal (aux-hello "world") "Hello, world!" "default name"
assert-equal (aux-hello) "Hello, world!" "no argument"
