; Project Team 7: DDR Game - CR16 game program
; Notes scroll up 1 tile row every 4 frames and reach the targets (row 6) at
; their chart time. A hold note's tail reaches down to where its end time is.
;
; Memory map (word addresses)
;   0x000-0x7FF code
;   0x500 STATUS[256] 0 pending, 1 being held, 2 finished
;   0x600 DHEAD[256]  0x700 DBOT[256]  rows the note is drawn on (0 = not drawn)
;   0x800-0xBFF  selected level:
;                0x800 TIMES[256]  0x900 LANES[256]  0xA00 ENDS[256] (0 = tap)
;                0xB00 N_NOTES     0xB01 END_FRAME
;   0xE00 variables, 0xE20 digit table, 0xE40/0xE80 pictures
;   0x8000 tile map (row*64 + col)
;   0xF000 FRAME_CNT (write = clear)  0xF002 KB_STATE  0xF003 KB_STICKY  0xF004 KB_CLR
;   0xF005-0xF008 KB_TS0-3
;   0xF00A AUDIO (write): bit0 pass LINE IN to speaker, bit1 play start sound, bit2 arm music detector
;   0xF00B STATUS (read): bit0 = song has started on LINE IN, bit1 = SW1 up (debug start)
;   0x1000-0x1FFF  LEVELS: level n at 0x1000 + n*0x400, same layout as the 0x800 window
;   0xF00C LEVEL (read): SW8:SW7, copied into 0x800 at round start
;
; Registers:  r0 = 0 always.  r1 now, r2 expire index, r3/r12/r13 loop variables
;   (kept by every subroutine which change r4-r11 and r15). r14 = return address (CALL label / JUC r14).

.equ W,           9         ; hit window, frames (+/- 150 ms)
.equ GRACE,       24        ; frames a key may stay down after a press
.equ PEN_PERIOD,  30        ; frames between "holding at the wrong time" penalties
.equ REL_TOL,     6         ; frames a hold may be released early and still count
.equ MUSIC_WAIT,  1786      ; 30 s: give up waiting for the song and go back to the title
.equ WAIT_10S,    595       ; 10 s of frames
.equ START_SCORE, 100
.equ HIT_PTS,     10
.equ HOLD_BONUS,  10
.equ MISS_PEN,    -20
.equ WRONG_PEN,   -10
.equ HOLD_PEN,    -5
.equ DROP_PEN,    -10

.equ SCORE,       0xE00
.equ MISSES,      0xE01
.equ GAMEOVER,    0xE02
.equ KBSTATE_V,   0xE03
.equ ACTIVE,      0xE04     ; [4] note index + 1 being held in each lane, 0 = none
.equ PEN_NEXT,    0xE08     ; [4] frame of the next "wrong hold" penalty per lane
.equ SAVE_UV,     0xE10
.equ SAVE_PAINT,  0xE11
.equ SAVE_CF,     0xE12
.equ V_NH,        0xE14     ; update_view scratch: new head, new bottom, old head, old bottom, lane
.equ V_NB,        0xE15
.equ V_OH,        0xE16
.equ V_OB,        0xE17
.equ V_LANE,      0xE18
; window address of the level header and the RAM copies
.equ N_NOTES_V,   0xE1A     ; this round's note count / end frame, copied from the level header
.equ END_FRAME_V, 0xE1B
.equ LEVEL_N,     0xB00     ; level header in the level window
.equ LEVEL_END,   0xB01

.equ TILE_SCORE,  0x80CE    ; row 3 col 14: SCORE digits
.equ TILE_MISSES, 0x80DE    ; row 3 col 30: MISSES digits
.equ BLANK,       0x2100

.org 0
        JMP reset

; draw_row(r5 row, r6 lane, r8 kind): draw the 2 tiles of one lane on one row
;   kind 0 = empty (rows 6-7 get the hollow target back), 1 = arrow top,
;   2 = arrow bottom, 3 = hold tail.   Keeps r4 r5 r6 r8; changes r7 r9 r10 r11.
draw_row:
        MOV r6, r9
        LSHI 2, r9              ; r9 = 4*lane (glyph offset)
        MOV r6, r11             ; r11 = colour bits: 0x2000 | (5+lane)<<8
        ADDI 5, r11
        LSHI 8, r11
        LUI 0x20, r10
        OR r10, r11
        CMPI 0, r8
        BNE dr_notclear
        CMPI 6, r5
        BEQ dr_t6
        CMPI 7, r5
        BEQ dr_t7
        LI BLANK, r11
        MOV r11, r10
        BUC dr_write
dr_t6:  MOVI 0x90, r10
        BUC dr_lane
dr_t7:  MOVI 0x92, r10
        BUC dr_lane
dr_notclear:
        CMPI 3, r8
        BEQ dr_tail
        CMPI 1, r8
        BEQ dr_k1
        MOVI 0x82, r10
        BUC dr_lane
dr_k1:  MOVI 0x80, r10
dr_lane:
        ADD r9, r10             ; glyph = base + 4*lane
        OR r10, r11
        MOV r11, r10
        ADDI 1, r10             ; right tile = next glyph
        BUC dr_write
dr_tail:
        MOVI 0xA0, r10
        OR r10, r11
        MOV r11, r10
        ADDI 1, r10
dr_write:                       ; r9 = 0x8000 + row*64 + 10 + 6*lane
        MOV r6, r9
        LSHI 1, r9
        MOV r9, r7
        LSHI 1, r7
        ADD r7, r9
        ADDI 10, r9
        MOV r5, r7
        LSHI 6, r7
        ADD r7, r9
        LUI 0x80, r7
        OR r7, r9
        STOR r11, r9
        ADDI 1, r9
        STOR r10, r9
        JUC r14


; paint_erase(r6 lane, r5 top, r4 bottom): empty rows top -> bottom (bottom clipped to 27)
; paint_draw (r6 lane, r5 top, r4 bottom): arrow on top, top+1, tail below
paint_erase:
        LI SAVE_PAINT, r15
        STOR r14, r15
        MOVI 0, r8
        BUC paint_common
paint_draw:
        LI SAVE_PAINT, r15
        STOR r14, r15
        MOVI 1, r8
paint_common:
        MOVI 27, r7
        CMP r4, r7
        BLE pc_loop
        MOV r7, r4
pc_loop:
        CMP r5, r4
        BGT pc_done
        CALL draw_row
        ADDI 1, r5
        CMPI 0, r8              ; erasing: kind stays 0
        BEQ pc_loop
        CMPI 3, r8              ; drawing: 1, 2, then 3 for the tail
        BEQ pc_loop
        ADDI 1, r8
        BUC pc_loop
pc_done:
        LI SAVE_PAINT, r15
        LOAD r14, r15
        JUC r14

; update_view(r12 = note): redraw the note if its rows changed since last time
update_view:
        LI SAVE_UV, r15
        STOR r14, r15
        LUI 0x08, r10           ; r4 = t
        ADD r12, r10
        LOAD r4, r10
        LUI 0x05, r10           ; r5 = status
        ADD r12, r10
        LOAD r5, r10
        MOVI 6, r6              ; r6 = head row: 6 when held or late, else 6 + (t-now)/4
        CMPI 1, r5
        BEQ uv_h
        SUB r1, r4
        CMPI 0, r4
        BGT uv_h
        LSHI -2, r4
        ADD r4, r6
uv_h:
        MOV r6, r7              ; r7 = bottom row
        ADDI 1, r7
        LUI 0x0A, r10
        ADD r12, r10
        LOAD r4, r10            ; end time (0 = tap)
        CMPI 0, r4
        BEQ uv_b
        SUB r1, r4
        CMPI 0, r4
        BGT uv_b
        LSHI -2, r4
        ADDI 7, r4              ; 6 + (end-now)/4 + 1
        CMP r4, r7
        BLE uv_b
        MOV r4, r7
uv_b:
        MOVI 27, r4
        CMP r7, r4
        BLE uv_c
        MOV r4, r7
uv_c:
        LUI 0x06, r10
        ADD r12, r10
        LOAD r8, r10            ; r8 = old head
        LUI 0x07, r11
        ADD r12, r11
        LOAD r9, r11            ; r9 = old bottom
        CMP r8, r6
        BNE uv_chg
        CMP r9, r7
        BEQ uv_ret
uv_chg:
        STOR r6, r10
        STOR r7, r11
        LI V_NH, r10
        STOR r6, r10
        ADDI 1, r10
        STOR r7, r10
        ADDI 1, r10
        STOR r8, r10
        ADDI 1, r10
        STOR r9, r10
        LUI 0x09, r10
        ADD r12, r10
        LOAD r6, r10
        LI V_LANE, r10
        STOR r6, r10
        ; draw the new rows first, then erase old rows that are no longer covered
        LI V_NH, r10
        LOAD r5, r10
        LI V_NB, r10
        LOAD r4, r10
        LI V_LANE, r10
        LOAD r6, r10
        CALL paint_draw
        LI V_OH, r10
        LOAD r8, r10
        CMPI 0, r8
        BEQ uv_ret
        ; old rows above the new top: [oh, min(ob, nh-1)]
        LI V_NH, r10
        LOAD r4, r10
        CMP r8, r4
        BGE uv_pb
        SUBI 1, r4
        LI V_OB, r10
        LOAD r9, r10
        CMP r9, r4
        BGE uv_pa1
        MOV r9, r4
uv_pa1:
        MOV r8, r5
        LI V_LANE, r10
        LOAD r6, r10
        CALL paint_erase
uv_pb:  ; old rows below the new bottom: [max(oh, nb+1), ob]
        LI V_NB, r10
        LOAD r5, r10
        LI V_OB, r10
        LOAD r4, r10
        CMP r4, r5
        BLE uv_ret
        ADDI 1, r5
        LI V_OH, r10
        LOAD r7, r10
        CMP r7, r5
        BLE uv_pb1
        MOV r7, r5
uv_pb1:
        LI V_LANE, r10
        LOAD r6, r10
        CALL paint_erase
uv_ret:
        LI SAVE_UV, r15
        LOAD r14, r15
        JUC r14

; erase_view(r12 = note): remove the note from the screen
erase_view:
        LI SAVE_UV, r15
        STOR r14, r15
        LUI 0x06, r10
        ADD r12, r10
        LOAD r5, r10
        CMPI 0, r5
        BEQ ev_ret
        STOR r0, r10
        LUI 0x07, r10
        ADD r12, r10
        LOAD r4, r10
        STOR r0, r10
        LUI 0x09, r10
        ADD r12, r10
        LOAD r6, r10
        CALL paint_erase
ev_ret:
        LI SAVE_UV, r15
        LOAD r14, r15
        JUC r14


; add_score(r5 = change): set GAMEOVER at 0, redraw digits
; inc_misses: misses + 1 (max 99), redraw digits
; show_score(r10 value) / show_misses(r10 value)
add_score:
        LI SCORE, r9
        LOAD r10, r9
        ADD r5, r10
        CMPI 1, r10
        BGT as_zero             ; 1 > score  ->  score <= 0
        LI 9999, r7
        CMP r10, r7
        BLE as_store
        MOV r7, r10
        BUC as_store
as_zero:
        MOVI 0, r10
        LI GAMEOVER, r7
        MOVI 1, r6
        STOR r6, r7
as_store:
        STOR r10, r9
show_score:
        LI TILE_SCORE, r9
        LI DIVS, r8
        MOVI 4, r11
        BUC show_num
inc_misses:
        LI MISSES, r9
        LOAD r10, r9
        CMPI 99, r10
        BEQ show_misses
        ADDI 1, r10
        STOR r10, r9
show_misses:
        LI TILE_MISSES, r9
        LI DIVS10, r8
        MOVI 2, r11
show_num:                       ; r10 value, r9 first tile, r8 divisor table, r11 digit count
        LOAD r7, r8
        ADDI 1, r8
        LI 0x2130, r6           ; white '0' on navy
sn_sub:
        CMP r7, r10
        BGT sn_put
        SUB r7, r10
        ADDI 1, r6
        BUC sn_sub
sn_put:
        STOR r6, r9
        ADDI 1, r9
        SUBI 1, r11
        CMPI 0, r11
        BNE show_num
        JUC r14


; clear_field: blank rows 8-27 and put the 4 hollow targets back
; draw_gfx(r4 picture, r5 tile word for lit squares): 16 rows starting at row 10
clear_field:
        LI SAVE_CF, r15
        STOR r14, r15
        LI BLANK, r11
        LI 0x8200, r9           ; row 8
        LI 0x8700, r8           ; row 28
cf_loop:
        STOR r11, r9
        ADDI 1, r9
        CMP r9, r8
        BNE cf_loop
        MOVI 0, r6
cf_lane:
        MOVI 0, r8
        MOVI 6, r5
        CALL draw_row
        MOVI 7, r5
        CALL draw_row
        ADDI 1, r6
        CMPI 4, r6
        BNE cf_lane
        LI SAVE_CF, r15
        LOAD r14, r15
        JUC r14

draw_gfx:
        LI BLANK, r6
        LI 0x8280, r7           ; row 10, col 0
        MOVI 16, r10
dg_row:
        MOVI 0, r8              ; column
dg_word:
        LOAD r9, r4
        ADDI 1, r4
        MOVI 16, r11
dg_bit:
        CMPI 0, r9
        BGT dg_on               ; 0 > word  ->  top bit set
        STOR r6, r7
        BUC dg_next
dg_on:  STOR r5, r7
dg_next:
        ADDI 1, r7
        LSHI 1, r9
        ADDI 1, r8
        CMPI 40, r8
        BEQ dg_rowend
        SUBI 1, r11
        CMPI 0, r11
        BNE dg_bit
        BUC dg_word
dg_rowend:
        ADDI 24, r7             ; skip the 24 invisible columns
        SUBI 1, r10
        CMPI 0, r10
        BNE dg_row
        JUC r14

reset:
        MOVI 0, r0
default_screen:
        LUI 0xF0, r10           ; LINE IN pass-through on
        ORI 0x0A, r10
        MOVI 1, r7
        STOR r7, r10
        CALL clear_field
        LI SCORE, r9
        STOR r0, r9
        MOVI 0, r10
        CALL show_score
        LI MISSES, r9
        STOR r0, r9
        MOVI 0, r10
        CALL show_misses
        LUI 0xF0, r10           ; forget old presses
        ORI 0x04, r10
        MOVI 15, r7
        STOR r7, r10
; when the level is read. loads the note count and end frame from xB00/xB01
wait_key:
        LUI 0xF0, r10
        ORI 0x03, r10
        LOAD r7, r10
        ANDI 15, r7
        CMPI 0, r7
        BEQ wait_key

        ; start sound + arm the music detector
        LUI 0xF0, r10
        ORI 0x0A, r10
        MOVI 7, r7              ; pass-through on, start sound, arm detector
        STOR r7, r10
        LUI 0xF0, r10
        LOAD r12, r10           ; r12 = frame of the key press (for the 30 s timeout)
        ; copy the selected level (SW8:SW7) into the 0x800 window
        LUI 0xF0, r10
        ORI 0x0C, r10
        LOAD r5, r10
        ANDI 3, r5
        LSHI 8, r5
        LSHI 2, r5              ; level * 0x400
        LUI 0x10, r6
        ADD r5, r6              ; r6 = source = 0x1000 + level*0x400
        LUI 0x08, r7            ; r7 = destination = 0x800
        LI 1024, r8             ; 0x400 words
copy_level:
        LOAD r9, r6
        STOR r9, r7
        ADDI 1, r6
        ADDI 1, r7
        SUBI 1, r8
        CMPI 0, r8
        BNE copy_level
        LI LEVEL_N, r10         ; read the selected level's note count and end frame
        LOAD r7, r10
        LI N_NOTES_V, r9
        STOR r7, r9
        LI LEVEL_END, r10
        LOAD r7, r10
        LI END_FRAME_V, r9
        STOR r7, r9
        MOVI 0, r11
zero_notes:
        LI N_NOTES_V, r10
        LOAD r10, r10
        CMP r10, r11
        BEQ zero_done
        LUI 0x05, r10
        ADD r11, r10
        STOR r0, r10
        LUI 0x06, r10
        ADD r11, r10
        STOR r0, r10
        LUI 0x07, r10
        ADD r11, r10
        STOR r0, r10
        ADDI 1, r11
        BUC zero_notes
zero_done:
        LI ACTIVE, r10
        MOVI 60, r7             ; 1 s grace for a key still down from the start press
        MOVI 4, r8
zero_lanes:
        STOR r0, r10            ; ACTIVE[lane] = 0
        ADDI 4, r10
        STOR r7, r10            ; PEN_NEXT[lane] = 60
        SUBI 3, r10
        SUBI 1, r8
        CMPI 0, r8
        BNE zero_lanes
        LI GAMEOVER, r10
        STOR r0, r10
        LI MISSES, r9
        STOR r0, r9
        LI START_SCORE, r10
        LI SCORE, r9
        STOR r10, r9
        CALL show_score
        MOVI 0, r2
wait_music:                     ; start when the song arrives on LINE IN (or right away if SW1 is up)
        LUI 0xF0, r10
        ORI 0x0B, r10
        LOAD r7, r10
        ANDI 3, r7              ; bit0 = song detected, bit1 = SW1 debug start
        CMPI 0, r7
        BNE music_go
wm_timeout:
        LUI 0xF0, r10           ; no song after 30 s: back to the title screen
        LOAD r6, r10
        SUB r12, r6
        LI MUSIC_WAIT, r7
        CMP r7, r6
        BGT wait_music
        JMP default_screen
music_go:
        LUI 0xF0, r10           ; the song just started: game clock = 0
        STOR r0, r10
        LUI 0xF0, r10           ; ignore presses made while waiting
        ORI 0x04, r10
        MOVI 15, r7
        STOR r7, r10

; main loop
main_loop:
        LUI 0xF0, r10
        LOAD r1, r10            ; r1 = now
        ORI 0x02, r10
        LOAD r4, r10
        LI KBSTATE_V, r9
        STOR r4, r9

        ; new key presses
        LUI 0xF0, r10
        ORI 0x03, r10
        LOAD r13, r10
        ANDI 15, r13            ; r13 = lanes pressed since last time
        CMPI 0, r13
        BEQ holds
        MOVI 0, r3
press_lane:
        MOVI 1, r5
        LSH r3, r5
        AND r13, r5
        CMPI 0, r5
        BEQ press_next
        LUI 0xF0, r10           ; r9 = frame the key went down
        ORI 0x05, r10
        ADD r3, r10
        LOAD r9, r10
        MOV r9, r5              ; key may stay down for GRACE frames without penalty
        ADDI GRACE, r5
        LI PEN_NEXT, r10
        ADD r3, r10
        STOR r5, r10
        MOV r2, r11             ; r11 = i
scan:
        LI N_NOTES_V, r10
        LOAD r10, r10
        CMP r10, r11
        BEQ no_match
        LUI 0x08, r10
        ADD r11, r10
        LOAD r5, r10            ; t
        MOV r9, r6
        ADDI W, r6
        CMP r5, r6              ; t > press + W: nothing left in reach
        BGT no_match
        ADDI W, r5
        CMP r5, r9              ; t + W < press: too late for this one
        BLT scan_next
        LUI 0x09, r10
        ADD r11, r10
        LOAD r6, r10
        CMP r6, r3
        BNE scan_next
        LUI 0x05, r10
        ADD r11, r10
        LOAD r6, r10
        CMPI 0, r6
        BNE scan_next
        ; hit
        MOV r11, r12
        LUI 0x0A, r5
        ADD r11, r5
        LOAD r6, r5
        CMPI 0, r6
        BEQ tap_hit
        MOVI 1, r6              ; hold note: now being held
        STOR r6, r10
        LI ACTIVE, r5
        ADD r3, r5
        MOV r11, r6
        ADDI 1, r6
        STOR r6, r5
        BUC award
tap_hit:
        MOVI 2, r6
        STOR r6, r10
        CALL erase_view
award:
        MOVI HIT_PTS, r5
        CALL add_score
        BUC press_next
scan_next:
        ADDI 1, r11
        BUC scan
no_match:
        LI WRONG_PEN, r5
        CALL add_score
press_next:
        ADDI 1, r3
        CMPI 4, r3
        BNE press_lane
        LUI 0xF0, r10
        ORI 0x04, r10
        STOR r13, r10

        ; hold notes in progress
holds:
        MOVI 0, r3
hold_lane:
        LI ACTIVE, r10
        ADD r3, r10
        LOAD r12, r10
        CMPI 0, r12
        BEQ hold_next
        SUBI 1, r12             ; r12 = note
        LUI 0x0A, r10
        ADD r12, r10
        LOAD r5, r10            ; end time
        CMP r1, r5
        BGE hold_ok             ; reached the end
        LI KBSTATE_V, r10
        LOAD r6, r10
        MOVI 1, r7
        LSH r3, r7
        AND r7, r6
        CMPI 0, r6
        BNE hold_still
        MOV r1, r6              ; let go: fine if within REL_TOL of the end
        ADDI REL_TOL, r6
        CMP r6, r5
        BGE hold_ok
        LI DROP_PEN, r5
        CALL add_score
        BUC hold_finish
hold_ok:
        MOVI HOLD_BONUS, r5
        CALL add_score
hold_finish:
        LUI 0x05, r10
        ADD r12, r10
        MOVI 2, r6
        STOR r6, r10
        CALL erase_view
        LI ACTIVE, r10
        ADD r3, r10
        STOR r0, r10
        LI PEN_NEXT, r10
        ADD r3, r10
        MOV r1, r6
        ADDI GRACE, r6
        STOR r6, r10
        BUC hold_next
hold_still:
        CALL update_view
hold_next:
        ADDI 1, r3
        CMPI 4, r3
        BNE hold_lane

        ; keys held down at the wrong time
        MOVI 0, r3
pen_lane:
        LI KBSTATE_V, r10
        LOAD r6, r10
        MOVI 1, r7
        LSH r3, r7
        AND r7, r6
        CMPI 0, r6
        BEQ pen_next
        LI ACTIVE, r10
        ADD r3, r10
        LOAD r6, r10
        CMPI 0, r6
        BNE pen_next
        LI PEN_NEXT, r10
        ADD r3, r10
        LOAD r6, r10
        CMP r6, r1
        BGT pen_next            ; not yet
        ADDI PEN_PERIOD, r6
        STOR r6, r10
        LI HOLD_PEN, r5
        CALL add_score
pen_next:
        ADDI 1, r3
        CMPI 4, r3
        BNE pen_lane

        ; notes that went past the targets (MISS)
expire:
        LI N_NOTES_V, r10
        LOAD r10, r10
        CMP r10, r2
        BEQ expire_done
        LUI 0x08, r10
        ADD r2, r10
        LOAD r5, r10
        ADDI W, r5
        CMP r1, r5              ; now <= t + W: still hittable
        BLE expire_done
        LUI 0x05, r10
        ADD r2, r10
        LOAD r6, r10
        CMPI 0, r6
        BNE expire_next
        MOVI 2, r6
        STOR r6, r10
        MOV r2, r12
        CALL erase_view
        CALL inc_misses
        LI MISS_PEN, r5
        CALL add_score
expire_next:
        ADDI 1, r2
        BUC expire
expire_done:

        ; end of game
        LI GAMEOVER, r10
        LOAD r6, r10
        CMPI 0, r6
        BEQ not_over
        JMP game_over
not_over:
        LI N_NOTES_V, r10
        LOAD r10, r10
        CMP r10, r2
        BNE render
        LI ACTIVE, r10
        LOAD r6, r10
        ADDI 1, r10
        LOAD r7, r10
        OR r7, r6
        ADDI 1, r10
        LOAD r7, r10
        OR r7, r6
        ADDI 1, r10
        LOAD r7, r10
        OR r7, r6
        CMPI 0, r6
        BNE render
        LI END_FRAME_V, r10
        LOAD r10, r10
        CMP r10, r1
        BGT render              ; song still playing
        JMP great_job

        ; move the notes on screen
render:
        MOV r2, r12
render_loop:
        LI N_NOTES_V, r10
        LOAD r10, r10
        CMP r10, r12
        BEQ render_done
        LUI 0x08, r10
        ADD r12, r10
        LOAD r5, r10
        SUB r1, r5              ; t - now
        CMPI 80, r5             ; more than 80 frames away: not on screen yet
        BLT render_done
        LUI 0x05, r10
        ADD r12, r10
        LOAD r6, r10
        CMPI 0, r6
        BNE render_next         ; held notes are drawn by the hold code, finished ones are gone
        CALL update_view
render_next:
        ADDI 1, r12
        BUC render_loop
render_done:
        JMP main_loop

; GAME OVER / GREAT JOB!: picture for 10 s, then back to the title screen
game_over:
        LUI 0xF0, r10
        ORI 0x0A, r10
        STOR r0, r10            ; mute LINE IN so the song stops on the speaker
        CALL clear_field
        LI GFX_OVER, r4
        LI 0x2901, r5           ; red squares
        CALL draw_gfx
        BUC wait_10s
great_job:
        CALL clear_field
        LI GFX_GREAT, r4
        LI 0x2A01, r5           ; green squares
        CALL draw_gfx
wait_10s:
        LUI 0xF0, r10
        LOAD r12, r10
w10_loop:
        LUI 0xF0, r10
        LOAD r6, r10
        SUB r12, r6
        LI WAIT_10S, r7
        CMP r7, r6
        BGT w10_loop
        JMP default_screen


; data
.org 0xE20
DIVS:   .word 1000, 100
DIVS10: .word 10, 1

.include "ddr_gfx.asm"
