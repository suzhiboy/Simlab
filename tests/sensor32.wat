(module
    ;; Enabled ramp sensor, 500..1499 mV over a 1 s virtual period.
    (global $enabled (mut i32) (i32.const 0))
    (func (export "abi_version") (result i32) i32.const 65536)
    (func (export "on_event") (param $kind i32) (param $us i64) (param $level i32)
        (result i32)
        (if (i32.eq (local.get $kind) (i32.const 2))
            (then (global.set $enabled (local.get $level))))
        (if (result i32) (global.get $enabled)
            (then
                (i32.add (i32.const 500)
                    (i32.wrap_i64
                        (i64.rem_u (i64.div_u (local.get $us) (i64.const 1000))
                                   (i64.const 1000)))))
            (else (i32.const 0)))))
