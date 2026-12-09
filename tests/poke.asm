        org 32768
start:  di
        ld a, 2
        ld (40000), a
loop:   jr loop
        end start
