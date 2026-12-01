[org 0x100]
jmp start

FALLDELAY equ 2              ; jitna bara number, utna slow girenge (2 = theek-thaak)

; ================= DATA =================
score:     dw 0
playerx:   dw 38             ; bucket ka left column (0 se 77)
framecnt:  dw 0              ; fall speed ke liye frame counter
lasttick:  dw 0              ; pichla tick (naya frame pehchanne ke liye)
seed:      dw 0              ; random number ka seed

tickcnt:   dw 0              ; timer ISR har tick pe badhata hai (0 se 17)
secleft:   dw 120            ; bache hue seconds (timer ISR ghatata hai)
dir:       dw 0              ; keyboard ISR: -1 = left, 0 = ruko, 1 = right
oldtimer:  dw 0, 0           ; purani int 8 ka address (offset, segment)
oldkb:     dw 0, 0           ; purani int 9 ka address

; 4 falling objects: har ka column (x), row (y), type
objx:      dw 0, 0, 0, 0
objy:      dw 0, 0, 0, 0
objt:      dw 0, 0, 0, 0     ; 0 = coin5, 1 = coin10, 2 = diamond, 3 = bomb

objtable:   dw coin5, coin10, diamond, bomb
pointtable: dw 5, 10, 15, 0
typemap:    db 0,0,0,0,1,1,1,2,2,3    ; 40% 5pts, 30% 10pts, 20% 15pts, 10% bomb

title:     db 'CATCH & SCORE', 0
ctrl1:     db 'Left / Right Arrow : Move the bucket', 0
ctrl2:     db 'Catch coins: 5, 10, 15 points', 0
ctrl3:     db 'Avoid the bomb! Game lasts 2 minutes', 0
pressent:  db 'Press Enter to Start', 0

timetxt:   db 'Time: 02:00', 0
scoretxt:  db 'Score: ', 0

overtxt:   db 'GAME OVER', 0
finaltxt:  db 'Final Score: ', 0
exittxt:   db 'Press any key to exit', 0

; ===== 3x3 OBJECTS: 9 characters (row by row) + 1 attribute (color) =====
coin5:     db ' ','_',' ',  '(','5',')',  ' ','-',' ',  0x0E   ; yellow
coin10:    db '/','-','\',  '|','$','|',  '\','-','/',  0x0A   ; green
diamond:   db ' ','^',' ',  '<','*','>',  ' ','v',' ',  0x0B   ; cyan
bomb:      db ' ',',',' ',  '/','@','\',  '\','_','/',  0x0C   ; red
bucket:    db '\',' ','/',  '|',' ','|',  '|','_','|',  0x0F   ; white (player)

; ================= SUBROUTINES =================

; ---------- clearscr: poori screen saaf ----------
clearscr:
    push es
    push ax
    push cx
    push di

    mov ax, 0xb800
    mov es, ax               ; ES = video memory
    xor di, di               ; DI = 0 (top-left)
    mov ax, 0x0720           ; space + white on black
    mov cx, 2000             ; 80*25 = 2000 cells
    cld
    rep stosw

    pop di
    pop cx
    pop ax
    pop es
    ret

; ---------- printstr: SI = string, DI = screen offset, BL = color ----------
printstr:
    push ax
    push si
    push di
    push es

    mov ax, 0xb800
    mov es, ax
    mov ah, bl               ; AH = attribute (color)
ps_next:
    lodsb                    ; AL = agla character, SI++
    cmp al, 0                ; 0 aya to string khatam
    je ps_done
    stosw                    ; screen pe char + color, DI += 2
    jmp ps_next
ps_done:
    pop es
    pop di
    pop si
    pop ax
    ret

; ---------- printnum: AX = number, DI = screen offset ----------
printnum:
    push ax
    push bx
    push cx
    push dx
    push di
    push es

    mov bx, 0xb800
    mov es, bx
    mov bx, 10               ; 10 se divide karenge
    mov cx, 0                ; digits ginne ke liye
pn_div:
    mov dx, 0
    div bx                   ; AX = AX / 10, DX = remainder (aakhri digit)
    add dl, 0x30             ; digit ko ASCII banao
    push dx                  ; stack pe rakho (ulta order theek karne ke liye)
    inc cx
    cmp ax, 0
    jne pn_div
pn_show:
    pop dx                   ; pehli digit pehle nikalti hai
    mov [es:di], dl          ; character
    mov byte [es:di+1], 0x0F ; color white
    add di, 2
    loop pn_show

    pop es
    pop di
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---------- printtime: AX = bache hue seconds (0 se 120), MM:SS timer pe likhta hai ----------
printtime:
    push ax
    push bx
    push dx
    push di
    push es

    mov bx, 0xb800
    mov es, bx
    mov bl, 60
    div bl                   ; AL = minutes, AH = seconds
    mov dx, ax               ; DL = minutes, DH = seconds
    add dl, 0x30
    mov di, (0*80+9)*2       ; minutes ki digit (col 9)
    mov [es:di], dl

    mov al, dh
    xor ah, ah
    mov bl, 10
    div bl                   ; AL = seconds ka tens, AH = ones
    add al, 0x30
    add ah, 0x30
    mov di, (0*80+11)*2      ; seconds (col 11, 12)
    mov [es:di], al
    mov [es:di+2], ah

    pop es
    pop di
    pop dx
    pop bx
    pop ax
    ret

; ---------- random: CX = limit, AX = random number (0 se CX-1) ----------
random:
    push dx

    mov ax, [seed]
    mov dx, 25173
    mul dx
    add ax, 13849            ; seed = seed*25173 + 13849
    mov [seed], ax
    mov al, ah               ; upar wali byte zyada random hoti hai
    xor ah, ah               ; AX = 0 se 255
    xor dx, dx
    div cx                   ; DX = AX % CX
    mov ax, dx

    pop dx
    ret

; ---------- getoffset: AX = row, CX = col  -->  DI = screen offset ----------
getoffset:
    push ax
    push dx

    mov dx, 80
    mul dx                   ; AX = row * 80
    add ax, cx               ; + col
    shl ax, 1                ; * 2 (har cell 2 byte)
    mov di, ax

    pop dx
    pop ax
    ret

; ---------- drawobject: SI = object ka address, DI = top-left offset ----------
drawobject:
    push ax
    push bx
    push cx
    push si
    push di
    push es

    mov ax, 0xb800
    mov es, ax
    mov ah, [si+9]           ; 10th byte = color
    mov bx, 3                ; 3 rows
do_row:
    mov cx, 3                ; har row mein 3 columns
do_col:
    lodsb                    ; AL = agla character
    stosw                    ; char + color screen pe
    loop do_col
    add di, 154              ; agli row: 160 - (3*2) = 154
    dec bx
    jnz do_row

    pop es
    pop di
    pop si
    pop cx
    pop bx
    pop ax
    ret

; ---------- eraseobject: DI = top-left offset, 3x3 jagah saaf ----------
eraseobject:
    push ax
    push bx
    push cx
    push di
    push es

    mov ax, 0xb800
    mov es, ax
    mov ax, 0x0720           ; space
    mov bx, 3
eo_row:
    mov cx, 3
eo_col:
    stosw
    loop eo_col
    add di, 154
    dec bx
    jnz eo_row

    pop es
    pop di
    pop cx
    pop bx
    pop ax
    ret

; ---------- drawline: row 1 pe lakeer (HUD ko game se alag karne ke liye) ----------
drawline:
    push ax
    push cx
    push di
    push es

    mov ax, 0xb800
    mov es, ax
    mov di, 160              ; row 1 ka start (1*80*2)
    mov ax, 0x08C4           ; '-' line character, dark gray
    mov cx, 80
    cld
    rep stosw

    pop es
    pop di
    pop cx
    pop ax
    ret

; ---------- waitkey: koi bhi key ka intezar ----------
waitkey:
    push ax
    mov ah, 0
    int 0x16
    pop ax
    ret

; ---------- waitenter: sirf Enter ka intezar ----------
waitenter:
    push ax
we_again:
    mov ah, 0
    int 0x16
    cmp al, 0x0D             ; Enter ka ASCII = 0Dh
    jne we_again             ; Enter nahi to dobara wait
    pop ax
    ret

; ================= INTERRUPT SERVICE ROUTINES =================

; ---------- timer ISR (int 8): har ~55ms pe khud chalti hai ----------
timer:
    push ax
    inc word [cs:tickcnt]
    cmp word [cs:tickcnt], 18        ; 18 tick = lagbhag 1 second
    jne t_end
    mov word [cs:tickcnt], 0
    dec word [cs:secleft]            ; 1 second guzra
t_end:
    mov al, 0x20
    out 0x20, al                     ; EOI: PIC ko batao ISR khatam
    pop ax
    iret

; ---------- keyboard ISR (int 9): har key dabne aur chhorne pe chalti hai ----------
kbisr:
    push ax
    in al, 0x60                      ; scan code keyboard port se
    cmp al, 0x4B                     ; left arrow dabi
    jne k_right
    mov word [cs:dir], -1
    jmp k_end
k_right:
    cmp al, 0x4D                     ; right arrow dabi
    jne k_relleft
    mov word [cs:dir], 1
    jmp k_end
k_relleft:
    cmp al, 0xCB                     ; left chhori (0x4B + 0x80)
    jne k_relright
    cmp word [cs:dir], -1
    jne k_end
    mov word [cs:dir], 0
    jmp k_end
k_relright:
    cmp al, 0xCD                     ; right chhori (0x4D + 0x80)
    jne k_end
    cmp word [cs:dir], 1
    jne k_end
    mov word [cs:dir], 0
k_end:
    mov al, 0x20
    out 0x20, al                     ; EOI
    pop ax
    iret

; ---------- hookisr: int 8 aur int 9 apni ISR se badlo ----------
hookisr:
    push ax
    push es

    xor ax, ax
    mov es, ax                       ; ES = 0 (IVT yahin hai)

    mov ax, [es:8*4]                 ; purani int 8 save
    mov [oldtimer], ax
    mov ax, [es:8*4+2]
    mov [oldtimer+2], ax
    mov ax, [es:9*4]                 ; purani int 9 save
    mov [oldkb], ax
    mov ax, [es:9*4+2]
    mov [oldkb+2], ax

    cli                              ; badalte waqt interrupt band
    mov word [es:8*4], timer
    mov [es:8*4+2], cs
    mov word [es:9*4], kbisr
    mov [es:9*4+2], cs
    sti

    pop es
    pop ax
    ret

; ---------- unhookisr: purani int 8 aur int 9 wapis (bohat zaroori!) ----------
unhookisr:
    push ax
    push es

    xor ax, ax
    mov es, ax

    cli
    mov ax, [oldtimer]
    mov [es:8*4], ax
    mov ax, [oldtimer+2]
    mov [es:8*4+2], ax
    mov ax, [oldkb]
    mov [es:9*4], ax
    mov ax, [oldkb+2]
    mov [es:9*4+2], ax
    sti

    pop es
    pop ax
    ret

; ================= GAME SUBROUTINES (PHASE II) =================

; ---------- newobject: BX = slot (0,2,4,6), is slot mein naya object ----------
newobject:
    push ax
    push cx
    push dx
    push si

    mov word [objy+bx], 2    ; line ke neeche se shuru

    mov ax, bx
    mov dx, 10
    mul dx                   ; AX = slot*20 (is slot ki lane ka start column)
    mov si, ax
    mov cx, 17
    call random              ; AX = 0 se 16
    add ax, si
    mov [objx+bx], ax        ; apni lane ke andar random column

    mov cx, 10
    call random              ; AX = 0 se 9
    mov si, ax
    mov al, [typemap+si]     ; random type chuno
    xor ah, ah
    mov [objt+bx], ax

    pop si
    pop dx
    pop cx
    pop ax
    ret

; ---------- initgame: sab kuch shuru ki halat mein ----------
initgame:
    push ax
    push bx
    push dx

    mov word [score], 0
    mov word [playerx], 38
    mov word [framecnt], 0
    mov word [tickcnt], 0
    mov word [secleft], 120
    mov word [dir], 0
    mov word [lasttick], 0

    mov ah, 0
    int 0x1a                 ; DX = BIOS ticks (sirf random seed ke liye)
    mov [seed], dx

    mov bx, 0
ig_loop:
    call newobject
    mov ax, bx
    shl ax, 1                ; slot*4
    add ax, 2
    mov [objy+bx], ax        ; objects alag-alag height se shuru (2, 6, 10, 14)
    add bx, 2
    cmp bx, 8                ; 4 slots * 2
    jne ig_loop

    pop dx
    pop bx
    pop ax
    ret

; ---------- drawfalling: sab 4 falling objects draw ----------
drawfalling:
    push ax
    push bx
    push cx
    push si
    push di

    mov bx, 0
df_loop:
    mov ax, [objy+bx]
    mov cx, [objx+bx]
    call getoffset           ; DI = position
    mov si, [objt+bx]
    shl si, 1                ; type * 2 (table mein words hain)
    mov si, [objtable+si]    ; SI = us object ka address
    call drawobject
    add bx, 2
    cmp bx, 8
    jne df_loop

    pop di
    pop si
    pop cx
    pop bx
    pop ax
    ret

; ---------- erasefalling: sab 4 falling objects saaf ----------
erasefalling:
    push ax
    push bx
    push cx
    push di

    mov bx, 0
ef_loop:
    mov ax, [objy+bx]
    mov cx, [objx+bx]
    call getoffset
    call eraseobject
    add bx, 2
    cmp bx, 8
    jne ef_loop

    pop di
    pop cx
    pop bx
    pop ax
    ret

; ---------- drawplayer ----------
drawplayer:
    push ax
    push cx
    push si
    push di

    mov ax, 21               ; bucket ki row
    mov cx, [playerx]
    call getoffset
    mov si, bucket
    call drawobject

    pop di
    pop si
    pop cx
    pop ax
    ret

; ---------- eraseplayer ----------
eraseplayer:
    push ax
    push cx
    push di

    mov ax, 21
    mov cx, [playerx]
    call getoffset
    call eraseobject

    pop di
    pop cx
    pop ax
    ret

; ================= SCREENS =================

; ---------- START SCREEN ----------
startscreen:
    call clearscr

    mov si, title
    mov di, (4*80+33)*2      ; row 4, col 33
    mov bl, 0x0E             ; yellow
    call printstr

    ; objects ki row (row 7): sab 3x3
    mov si, coin5
    mov di, (7*80+26)*2
    call drawobject
    mov si, coin10
    mov di, (7*80+32)*2
    call drawobject
    mov si, diamond
    mov di, (7*80+38)*2
    call drawobject
    mov si, bomb
    mov di, (7*80+44)*2
    call drawobject
    mov si, bucket
    mov di, (7*80+50)*2
    call drawobject

    mov si, ctrl1
    mov di, (12*80+22)*2
    mov bl, 0x07
    call printstr
    mov si, ctrl2
    mov di, (13*80+25)*2
    call printstr
    mov si, ctrl3
    mov di, (14*80+22)*2
    call printstr

    mov si, pressent
    mov di, (17*80+30)*2
    mov bl, 0x0A             ; green
    call printstr
    ret

; ---------- GAME SCREEN (ab sirf HUD, objects loop mein aayenge) ----------
gamescreen:
    call clearscr

    ; Timer (top-left)
    mov si, timetxt
    mov di, (0*80+2)*2
    mov bl, 0x0E
    call printstr

    ; Score (top-right)
    mov si, scoretxt
    mov di, (0*80+68)*2
    mov bl, 0x0F
    call printstr
    mov ax, [score]
    mov di, (0*80+75)*2
    call printnum

    call drawline

    ; pehli baar objects aur player draw
    call drawfalling
    call drawplayer
    ret

; ---------- END SCREEN ----------
endscreen:
    call clearscr

    mov si, overtxt
    mov di, (8*80+35)*2
    mov bl, 0x0C             ; red
    call printstr

    mov si, finaltxt
    mov di, (11*80+33)*2
    mov bl, 0x0F
    call printstr
    mov ax, [score]
    mov di, (11*80+46)*2
    call printnum

    mov si, exittxt
    mov di, (15*80+29)*2
    mov bl, 0x07
    call printstr
    ret

; ================= MAIN =================
start:
    cld
    call startscreen
    call waitenter           ; Enter ke baghair aage nahi
    call initgame
    call gamescreen
    call hookisr             ; ab se timer aur keyboard hamari ISR chalayegi

; ---------- GAME LOOP: har BIOS tick (~55ms) pe ek frame ----------
gameloop:
wait_tick:
    mov ax, [tickcnt]        ; timer ISR isay badhati rehti hai
    cmp ax, [lasttick]
    je wait_tick             ; tick nahi badla to ruko
    mov [lasttick], ax

    ; ----- 2 minute timer (ISR secleft ghatati hai) -----
    mov ax, [secleft]
    cmp ax, 0
    jg timeok
    jmp gameend              ; time khatam
timeok:
    call printtime           ; AX = bache hue seconds

    ; ----- purani positions saaf -----
    call erasefalling
    call eraseplayer

    ; ----- bucket move (dir ko keyboard ISR set karti hai) -----
    mov ax, [dir]
    shl ax, 1                ; -2, 0 ya +2 columns
    add [playerx], ax
    cmp word [playerx], 0
    jge leftok
    mov word [playerx], 0    ; left boundary
leftok:
    cmp word [playerx], 77
    jle rightok
    mov word [playerx], 77   ; right boundary (77+3 = 80)
rightok:

    ; ----- objects neeche girao (har FALLDELAY frames baad 1 row) -----
    inc word [framecnt]
    cmp word [framecnt], FALLDELAY
    jb skipfall
    mov word [framecnt], 0

    mov bx, 0
fall_loop:
    inc word [objy+bx]
    cmp word [objy+bx], 19   ; bucket ke top tak pahuncha?
    jb fall_next

    ; ----- collision: object aur bucket ke columns overlap? -----
    mov ax, [objx+bx]
    mov dx, [playerx]
    mov cx, ax
    add cx, 2                ; object ka right edge
    cmp cx, dx
    jl nohit                 ; object bucket ke left mein
    add dx, 2                ; bucket ka right edge
    cmp ax, dx
    jg nohit                 ; object bucket ke right mein

    ; ----- HIT -----
    cmp word [objt+bx], 3
    jne coinhit
    jmp gameend              ; bomb pakda, game khatam
coinhit:
    mov si, [objt+bx]
    shl si, 1
    mov ax, [pointtable+si]
    add [score], ax          ; points add
    call newobject           ; naya object upar se
    jmp fall_next

nohit:
    cmp word [objy+bx], 22
    jb fall_next
    call newobject           ; miss ho gaya, naya object upar se
fall_next:
    add bx, 2
    cmp bx, 8
    jne fall_loop
skipfall:

    ; ----- live score + nayi positions draw -----
    mov ax, [score]
    mov di, (0*80+75)*2
    call printnum
    call drawfalling
    call drawplayer
    jmp gameloop

; ---------- GAME KHATAM ----------
gameend:
    call unhookisr           ; purani int 8 / int 9 wapis, warna system hang
    mov ax, 0x0C00           ; keyboard buffer saaf
    int 0x21
    call endscreen
    call waitkey
    call clearscr

    mov ax, 0x4c00           ; program exit
    int 0x21