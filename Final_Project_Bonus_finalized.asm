; COE324 Final Project - integrated HCS12 program
; MC9S12DT256 / APS12DT256SLK, assumed 2 MHz bus
; AN5 = potentiometer, AN4 = photoresistor/phototransistor
; PB7..PB4 = active-low LEDs, PB3..PB0 = active-low DIP inputs
; PA0 = password success LED, PA1 = darkness LED (active-high)
; PP0 = PB1 external IRQ button
;
; BONUS: six external LEDs on one SN74HC595, separate from LCD.
; PT2 / J6 M50 -> pin 14 DATA; PT3 / J6 M52 -> pin 11 CLK
; PT4 / J6 M54 -> pin 12 LATCH; PT5 / J6 M56 -> pin 13 /OE
; Pins 16 and 10 -> +5V; pin 8 -> common GND; pin 9 unused.
; Each LED: output -> 2.2k resistor -> anode; cathode -> GND.
; 100nF between pins 16 and 8; keep the schematic's pull resistors.
; QA pin 15: D1 red, bottom left; QB pin 1: D2 green, bottom middle
; QC pin 2: D3 red, bottom right; QD pin 3: D4 green, middle left
; QE pin 4: D5 green, middle right; QF pin 5: D6 yellow, top
; QG pin 6 and QH pin 7 are unused outputs: leave unconnected.
; D1 startup, D2 correct password, D3 first Task1, D4 first Tasks2/3,
; D5 Task4 starts, D6 Task4 finishes. Previous LEDs stay ON.

            XDEF  Entry, _Startup
            ABSENTRY Entry
            INCLUDE 'derivative.inc'

ROMStart    EQU   $4000

            ORG   RAMStart
DATA        DS.B  1
TASK_MODE        DS.B  1       ; 1=Task1, 2=Tasks2/3
TICKS       DS.B  1       ; interrupts in current phase
STOPFLAG    DS.B  1       ; PB1 requested ending
OLDMODE     DS.B  1
LIGHT       DS.B  1
LEDBIT      DS.B  1
STEPWAIT    DS.B  1
FRAMEPOS    DS.B  1
COLPOS      DS.B  1
TREE        DS.B  1       ; BONUS: $01,$03,$07,$0F,$1F,$3F

            ORG   ROMStart
Entry:
_Startup:
            LDS   #RAMEnd+1
            SEI

; BONUS: clear the external register, then light D1 immediately.
; Use Port T as GPIO; leave the modulus timer and LCD SPI alone.
            BCLR  TIOS,#$3C
            BCLR  OC7M,#$3C
            BSET  PTT,#$20       ; /OE=1: outputs disabled
            BCLR  PTT,#$1C       ; DATA, CLK, LATCH initially LOW
            BSET  DDRT,#$3C      ; PT2..PT5 outputs
            CLR   TREE
            JSR   TREE_SEND
            BCLR  PTT,#$20       ; /OE=0: enable cleared outputs
            JSR   TREE_NEXT      ; D1: program started

            CLR   STOPFLAG
            CLR   TICKS
            CLR   TASK_MODE
            CLR   OLDMODE
            MOVB  #$FF,PORTB
            MOVB  #$F0,DDRB
            BSET  PUCR,#$02
            BCLR  PORTA,#$03
            BSET  DDRA,#$03
            MOVB  #$FE,DDRP   ; PP0 input (PB1 IRQ)
            MOVB  #$C0,INTCR  ; enable IRQ, edge-sensitive
            MOVB  #$C0,ATD0CTL2
            MOVB  #$08,ATD0CTL3
            MOVB  #$80,ATD0CTL4   ; 8-bit mode

            MOVB  #$10,MODRR
            BSET  PTM,#$08
            MOVB  #$38,DDRM
            MOVB  #$52,SPI0CR1
            MOVB  #$10,SPI0CR2
            MOVB  #$00,SPI0BR
            JSR   Delay40
            CLRA
            JSR   SENDSPI

; LCD initialization specified in the lab
            LDAA  #$33
            JSR   SENDINST
            LDAA  #$32
            JSR   SENDINST
            LDAA  #$28
            JSR   SENDINST
            LDAA  #$08
            JSR   SENDINST
            LDAA  #$01
            JSR   SENDINST
            JSR   Delay2
            LDAA  #$06
            JSR   SENDINST
            LDAA  #$0E
            JSR   SENDINST

; Password display from PASS via indexed addressing
            LDX   #PASS
            LDY   #5
            JSR   PRINT_CHAR
            INX                  ; skip space
            PSHX
            LDAA  #$C0
            JSR   SENDINST
            PULX
            LDY   #8
            JSR   PRINT_CHAR

WAIT_PWD:   LDAA  PORTB
            ANDA  #$0F
            EORA  #$0F         ; active-low DIP -> binary password
            CMPA  Q3
            BNE   WAIT_PWD

            JSR   TREE_NEXT      ; D2: correct password entered
            BSET  PORTA,#$01
            LDAA  #$01
            JSR   SENDINST
            JSR   Delay2
            LDX   #OKMSG
            LDY   #7
            JSR   PRINT_CHAR

; Keep CORRECT visible for approximately 2 seconds.
; Interrupts remain masked, and PA0 stays ON.
            LDY   #40
SHOW_OK:    JSR   Delay50
            DEY
            BNE   SHOW_OK

; Timer: 500 ms with 2 MHz bus / 16 and MCCNT=62500
            MOVB  #1,TASK_MODE
            CLR   TICKS
            MOVB  #$80,MCFLG
            MOVB  #$C7,MCCTL
            MOVW  #62500,MCCNT
            CLI

MAIN:       TST   STOPFLAG
            LBNE  TASK4
            LDAA  TASK_MODE
            CMPA  OLDMODE
            BEQ   RUN_CURRENT
            STAA  OLDMODE
            CMPA  #1
            BEQ   ENTER_TASK1
            JMP   ENTER_TASK23

ENTER_TASK1:
; BONUS: advance only on the FIRST visit; task modes repeat.
            LDAA  TREE
            CMPA  #$03
            BNE   T1_TREE_DONE
            JSR   TREE_NEXT      ; D3: Task1 begins
T1_TREE_DONE:
            BCLR  PORTA,#$02
            MOVB  #$80,LEDBIT
            MOVB  #$FF,PORTB
            LDAA  #$01
            JSR   SENDINST
            JSR   Delay2
            JMP   RUN_CURRENT

ENTER_TASK23:
            LDAA  TREE
            CMPA  #$07
            BNE   T23_TREE_DONE
            JSR   TREE_NEXT      ; D4: Tasks2/3 begin for first time
T23_TREE_DONE:
            MOVB  #$FF,PORTB
            LDAA  #$01
            JSR   SENDINST
            JSR   Delay2

RUN_CURRENT:
            LDAA  TASK_MODE
            CMPA  #1
            BEQ   DO_TASK1
            JMP   DO_TASK23

DO_TASK1:
; Show one lit LED, then wait depending on potentiometer AN5
            LDAA  LEDBIT
            EORA  #$F0
            ORAA  #$0F
            STAA  PORTB
            MOVB  #$85,ATD0CTL5   ; 8-bit, single AN5 conversion
T1_ADC:     BRCLR ATD0STAT0,#$80,T1_ADC
            LDAA  ATD0DR0L
            CMPA  #64
            BHS   T1_MED1
            MOVB  #20,STEPWAIT   ; approximately 1000 ms
            BRA   T1_WAIT
T1_MED1:    CMPA  #128
            BHS   T1_MED2
            MOVB  #12,STEPWAIT   ; approximately 600 ms
            BRA   T1_WAIT
T1_MED2:    CMPA  #192
            BHS   T1_FAST
            MOVB  #6,STEPWAIT    ; approximately 300 ms
            BRA   T1_WAIT
T1_FAST:    MOVB  #2,STEPWAIT    ; approximately 100 ms
T1_WAIT:    TST   STOPFLAG
            LBNE  TASK4
            LDAA  TASK_MODE
            CMPA  #1
            LBNE  MAIN
            JSR   Delay50
            DEC   STEPWAIT
            BNE   T1_WAIT
            LSR   LEDBIT
            LDAA  LEDBIT
            CMPA  #$08
            BNE   T1_REPEAT
            MOVB  #$80,LEDBIT
T1_REPEAT:  JMP   MAIN

DO_TASK23:
            MOVB  #$84,ATD0CTL5   ; single AN4 conversion
T23_ADC:    BRCLR ATD0STAT0,#$80,T23_ADC
            LDAA  ATD0DR0L
            STAA  LIGHT
                        CMPA  #$30
            BHI   T23_DARK

            BCLR  PORTA,#$02    ; Light: LED OFF
            BRA   T23_DISPLAY

T23_DARK:   BSET  PORTA,#$02    ; Darkness: LED ON
T23_DISPLAY:
            LDAA  #$80          ; beginning of LCD first line
            JSR   SENDINST
            LDX   #VALUE_MSG   ; write "Val:"
            LDY   #4
            JSR   PRINT_CHAR
            LDAA  #$20        ; send ASCII space explicitly
            JSR   SENDDATA
            LDAA  LIGHT        ; write the two hexadecimal digits
            JSR   HEX_LCD
            LDAA  #$20        ; clear final LCD character position
            JSR   SENDDATA
            JMP   MAIN

;**************************************************************
;* TASK 4: PB1 PRESSED - SCROLL ONCE, THEN HALT
;**************************************************************
; IRQ service routine sets STOPFLAG. Main loop enters here.
; Use the same LCD, no reinitialization or second reset vector.
TASK4:      SEI
            MOVB  #$00,INTCR       ; disable IRQ
            MOVB  #$00,MCCTL       ; stop 500 ms interrupt timer
            MOVB  #$80,MCFLG       ; clear pending timer flag
            MOVB  #$FF,PORTB       ; LEDs on PB7..PB4 OFF
            BCLR  PORTA,#$03      ; PA0, PA1 OFF

; BONUS: light D5 at Task4 entry. If PB1 was pressed early,
; add any missing earlier LEDs first, 50ms apart, in order.
T4_TREE:    LDAA  TREE
            CMPA  #$1F
            BHS   T4_TREE_DONE
            JSR   TREE_NEXT
            LDAA  TREE
            CMPA  #$1F
            BHS   T4_TREE_DONE
            JSR   Delay50
            BRA   T4_TREE
T4_TREE_DONE:

            LDAA  #$01            ; LCD clear
            JSR   SENDINST
            JSR   Delay2

; Timer polling, 200 ms: MCCNT=25000 @ 2MHz / 16.
; Reconfigure timer without interrupt enable (MCCTL=$47).
            MOVB  #$47,MCCTL
            CLR   FRAMEPOS

; Frame p=0 is blank, then string enters from the right.
; Each frame writes 8 character positions on the second row.
FRAME:      MOVB  #$80,MCFLG
            MOVW  #25000,MCCNT

            LDAA  #$C0            ; DDRAM start, second line
            JSR   SENDINST
            CLR   COLPOS

COLUMN:     LDAB  FRAMEPOS
            ADDB  COLPOS
            CMPB  #8
            BLO   PUT_SPACE
            CMPB  #25            ; 8 + 17 characters
            BHS   PUT_SPACE
            SUBB  #8
            LDX   #ENDMSG
            ABX
            LDAA  0,X
            BRA   PUT_CHAR
PUT_SPACE:  LDAA  #' '
PUT_CHAR:   JSR   SENDDATA
            INC   COLPOS
            LDAA  COLPOS
            CMPA  #8
            BNE   COLUMN

; Time since start of this frame >= 200 ms (includes LCD writes).
WAIT200:    BRCLR MCFLG,#$80,WAIT200
            INC   FRAMEPOS
            LDAA  FRAMEPOS
            CMPA  #26            ; blank final frame p=25
            BNE   FRAME

; All characters have left the display: shut down permanently.
            MOVB  #$00,MCCTL
            LDAA  #$01
            JSR   SENDINST
            JSR   Delay2
            LDAA  #$08
            JSR   SENDINST
            MOVB  #$FF,PORTB
            BCLR  PORTA,#$03
            JSR   TREE_NEXT      ; D6: last task finished, tree stays ON
FOREVER:    BRA   FOREVER

; MC timer ISR: 20 ticks Task1, 40 ticks Task2+3, repeat
MYISR1:   MOVB  #$80,MCFLG
            INC   TICKS
            LDAA  TASK_MODE
            CMPA  #1
            BNE   MC_TASK23
            LDAA  TICKS
            CMPA  #20
            BLO   MC_DONE
            CLR   TICKS
            MOVB  #2,TASK_MODE
            BRA   MC_DONE
MC_TASK23:  LDAA  TICKS
            CMPA  #40
            BLO   MC_DONE
            CLR   TICKS
            MOVB  #1,TASK_MODE
MC_DONE:    RTI

; IRQ on PP0, triggered by PB1
MYISR2:    MOVB  #1,STOPFLAG
            RTI

; BONUS: add one LED cumulatively, stopping after the sixth.
; Preserve A and B so existing task/LCD code can call these safely.
; Only the main program calls these routines, not the ISRs.
TREE_NEXT:  PSHA
            LDAA  TREE
            CMPA  #$3F
            BHS   TREE_DONE
            LSLA
            ORAA  #$01
            STAA  TREE
            JSR   TREE_SEND
TREE_DONE:  PULA
            RTS

; Send eight bits, MSB first, to the external SN74HC595.
; This uses GPIO and does not send anything through LCD SPI0.
TREE_SEND:  PSHA
            PSHB
            LDAA  TREE
            LDAB  #8
            BCLR  PTT,#$10       ; LATCH LOW during shifting
            BCLR  PTT,#$08       ; CLK LOW
TREE_BIT:   LSLA                 ; carry = next data bit
            BCS   TREE_ONE
            BCLR  PTT,#$04       ; DATA=0
            BRA   TREE_CLOCK
TREE_ONE:   BSET  PTT,#$04       ; DATA=1
TREE_CLOCK: NOP
            NOP
            BSET  PTT,#$08       ; rising CLK shifts one bit
            NOP
            NOP
            BCLR  PTT,#$08
            DECB
            BNE   TREE_BIT
            BSET  PTT,#$10       ; rising LATCH updates all LEDs
            NOP
            NOP
            BCLR  PTT,#$10
            PULB
            PULA
            RTS

; Send Y characters from address X, using indexed mode
PRINT_CHAR: LDAA  1,X+
            PSHX
            PSHY
            JSR   SENDDATA
            PULY
            PULX
            DEY
            BNE   PRINT_CHAR
            RTS

; Convert unsigned 8-bit ADC value to ASCII hexadecimal
HEX_LCD:    PSHA
            LSRA
            LSRA
            LSRA
            LSRA
            BSR   HEX_ASCII
            JSR   SENDDATA
            PULA
            ANDA  #$0F
            BSR   HEX_ASCII
            JSR   SENDDATA
            RTS
HEX_ASCII:  CMPA  #10
            BLO   HEX_DIGIT
            ADDA  #7
HEX_DIGIT:  ADDA  #$30
            RTS

; SPI/LCD code: matching repository wiring (RS=$40, E=$80)
SENDSPI:    BRCLR SPI0SR,#$20,*
            STAA  SPI0DR
SPI_DONE:   BRCLR SPI0SR,#$80,SPI_DONE
            MOVB  SPI0DR,DATA
            RTS

SENDINST:   TAB
            LSRA
            LSRA
            LSRA
            LSRA
            JSR   SENDNIB
            TBA
            ANDA  #$0F
            JSR   SENDNIB
            RTS
SENDDATA:   TAB
            LSRA
            LSRA
            LSRA
            LSRA
            ORAA  #$40
            JSR   SENDNIB
            TBA
            ANDA  #$0F
            ORAA  #$40
            JSR   SENDNIB
            RTS
SENDNIB:    JSR   SENDSPI       ; E=0
            ORAA  #$80
            JSR   SENDSPI       ; E=1
            ANDA  #$7F
            JSR   SENDSPI       ; E=0
            JSR   LCDWAIT       ; short delay per nibble
            RTS

; Standard LCD instruction settling delay (conservative).
; LCD data writes must NOT consume 40ms per nibble, otherwise
; Task 4 can never show one full 8-character frame per 200ms.
LCDWAIT:    PSHX
            LDX   #100
LCD_LOOP:   PSHB
            PULB
            PSHB
            PULB
            DEX
            BNE   LCD_LOOP
            PULX
            RTS

; Extra delay after LCD clear, which needs longer than data write.
Delay2:     PSHY
            LDY   #10
D2_LOOP:    JSR   LCDWAIT
            DEY
            BNE   D2_LOOP
            PULY
            RTS

; ~40ms startup delay at assumed 2MHz bus.
Delay40:    PSHX
            LDX   #4231
D40_LOOP:   PSHB
            PULB
            PSHB
            PULB
            PSHB
            PULB
            DEX
            BNE   D40_LOOP
            PULX
            RTS

; ~50ms, based on the same loop timing
Delay50:    PSHX
            LDX   #5263
D50_LOOP:   PSHB
            PULB
            PSHB
            PULB
            PSHB
            PULB
            DEX
            BNE   D50_LOOP
            PULX
            RTS

; Required ROM labels
Q3      DC.B  1 ; CHANGE
PASS      DC.B  'Enter Password'
OKMSG       DC.B  'CORRECT'
VALUE_MSG   DC.B  'Val:'
ENDMSG      DC.B  'Program has Ended'

            ORG   $FFCA
            DC.W  MYISR1
            ORG   $FFF2
            DC.W  MYISR2
            ORG   $FFFE
            DC.W  Entry
            END
