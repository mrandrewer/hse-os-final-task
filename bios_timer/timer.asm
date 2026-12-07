TITLE BIOS_TIMER ; Таймер обратного отсчёта с обработчиком BIOS INT 1Ch

.MODEL SMALL
.386
.STACK 1000h                   ; Стек для вызовов процедур и прерываний

PIT_HZ          EQU 1193182   ; Входная частота таймера PIT, Гц
START_SECONDS   EQU 10
START_CLOCKS    EQU START_SECONDS * PIT_HZ

; Сегмент данных.
.DATA

; Данные для вывода на экран
screenTitle     DB 'BIOS countdown timer', 13, 10
                DB 'Space: start/pause   R: reset   Esc: exit', 0
minutes         DB '00:', 0
ready           DB '  READY  ', 0
active          DB '  RUNNING', 0
paused          DB '  PAUSED ', 0
timeUp          DB '  TIME UP', 0
newline         DB 13, 10, 0

lastTick        DD 0            ; Показание, прочитанное на прошлом проходе цикла
remainingClocks DD START_CLOCKS ; Остаток времени во входных тактах PIT
running         DB 0            ; 1 — отсчёт идёт, 0 — остановлен
shownSeconds    DB 0FFh         ; Последнее показанное число секунд
shownStatus     DW 0            ; Смещение последней показанной надписи

; Сегмент кода. Точка входа MAIN и процедуры таймера.
.CODE

; Эти две переменные доступны обработчику через CS даже при чужом DS.
oldVector DD 0                 ; Смещение и сегмент старого вектора INT 1Ch
ticks     DD 0                 ; Счётчик тиков, увеличиваемый обработчиком

; Процедура обработки прерывания. BIOS вызывает INT 1Ch из обработчика IRQ0.
; Обращаемся к счётчику через CS, так как DS мог принадлежать прерванному коду.
SUBR_INT PROC FAR
    PUSHF
    INC DWORD PTR CS:[ticks]
    POPF
    JMP DWORD PTR CS:[oldVector]    ; Прежний обработчик завершится командой IRET
SUBR_INT ENDP

MAIN PROC NEAR
    MOV AX, @Data
    MOV DS, AX                ; Настраиваем регистр сегмента данных
    CLD                       ; Строки просматриваем от начала к концу

    ; Устанавливаем текстовый режим 80x25 и выводим подсказку.
    MOV AX, 0003h
    INT 10h
    MOV SI, OFFSET screenTitle
    CALL PRINT_STRING

    ; Запоминаем прежний вектор INT 1Ch. DOS возвращает адрес в ES:BX.
    MOV AX, 351Ch
    INT 21h
    MOV WORD PTR CS:[oldVector], BX
    MOV WORD PTR CS:[oldVector + 2], ES

    ; Устанавливаем новый обработчик. Его адрес передаём в DS:DX.
    PUSH DS
    MOV DX, OFFSET SUBR_INT
    PUSH CS
    POP DS
    MOV AX, 251Ch
    INT 21h
    POP DS

MainLoop:
    CALL UPDATE_COUNTDOWN

    ; Сначала проверяем буфер клавиатуры, затем читаем готовый символ.
    ; Функция проверки возвращает ZF = 1, если буфер клавиатуры пуст.
    MOV AH, 01h
    INT 16h
    JZ Redraw
    XOR AH, AH
    INT 16h

    ; Esc завершает программу, пробел запускает или ставит на паузу.
    CMP AL, 1Bh
    JE ExitProgram
    CMP AL, ' '
    JE ToggleTimer
    OR AL, 20h                ; Принимаем и R, и r
    CMP AL, 'r'
    JNE Redraw

    ; Сброс останавливает отсчёт и возвращает начальное время.
    MOV BYTE PTR [running], 0
    MOV DWORD PTR [remainingClocks], START_CLOCKS
    JMP Redraw

ToggleTimer:
    CMP DWORD PTR [remainingClocks], 0
    JE Redraw                 ; После окончания сначала нужен сброс
    XOR BYTE PTR [running], 1

Redraw:
    CALL DRAW_COUNTDOWN
    HLT                       ; Ждём следующее прерывание
    JMP MainLoop

ExitProgram:
    MOV SI, OFFSET newline
    CALL PRINT_STRING

    ; Восстанавливаем старый вектор, пока код обработчика ещё в памяти.
    LDS DX, CS:[oldVector]
    MOV AX, 251Ch
    INT 21h
    MOV AX, 4C00h
    INT 21h
MAIN ENDP

; Обновление отсчёта по разности показаний счётчика.
UPDATE_COUNTDOWN PROC NEAR
    MOV EAX, CS:[ticks]        ; Читаем весь счётчик одной командой
    MOV EDX, EAX
    SUB EAX, [lastTick]        ; Разность сохраняется и при переполнении
    MOV [lastTick], EDX        ; Тики за время паузы тоже отмечаем прочитанными
    CMP BYTE PTR [running], 0
    JE UpdateDone

    ; Переводим тики в такты PIT (умножаем на 65536).
    ; Больше 65535 тиков заведомо исчерпывают отсчёт и не помещаются после сдвига.
    CMP EAX, 0FFFFh
    JA TimerExpired
    SHL EAX, 16
    CMP EAX, [remainingClocks]
    JAE TimerExpired
    SUB [remainingClocks], EAX
UpdateDone:
    RET
TimerExpired:
    MOV DWORD PTR [remainingClocks], 0
    MOV BYTE PTR [running], 0
    RET
UPDATE_COUNTDOWN ENDP

; Вывод времени и состояния. Строку меняем, если изменились секунды или статус.
DRAW_COUNTDOWN PROC NEAR
    ; Округляем вверх, чтобы 00:00 появилось только по истечении времени.
    MOV EAX, [remainingClocks]
    ADD EAX, PIT_HZ - 1
    XOR EDX, EDX
    MOV ECX, PIT_HZ
    DIV ECX

    ; По остатку времени и признаку отсчёта выбираем надпись.
    MOV SI, OFFSET timeUp
    TEST AL, AL
    JZ CheckDisplay
    MOV SI, OFFSET active
    CMP BYTE PTR [running], 0
    JNE CheckDisplay
    MOV SI, OFFSET paused
    CMP DWORD PTR [remainingClocks], START_CLOCKS
    JNE CheckDisplay
    MOV SI, OFFSET ready
CheckDisplay:
    CMP AL, [shownSeconds]
    JNE DrawLine
    CMP SI, [shownStatus]
    JE DisplayDone

DrawLine:
    MOV [shownSeconds], AL
    MOV [shownStatus], SI

    ; Переводим курсор на четвёртую строку и выводим минуты.
    MOV AH, 02h
    XOR BH, BH
    MOV DX, 0300h
    INT 10h
    MOV SI, OFFSET minutes
    CALL PRINT_STRING

    ; AAM выделяет десятки секунд в AH, единицы в AL.
    MOV AL, [shownSeconds]
    AAM
    PUSH AX
    MOV AL, AH
    ADD AL, '0'
    CALL PRINT_CHAR
    POP AX
    ADD AL, '0'
    CALL PRINT_CHAR

    MOV SI, [shownStatus]
    CALL PRINT_STRING
DisplayDone:
    RET
DRAW_COUNTDOWN ENDP

; Вывод строки, заданной адресом DS:SI и завершающейся нулём.
PRINT_STRING PROC NEAR
    LODSB
    TEST AL, AL
    JZ StringDone
    CALL PRINT_CHAR
    JMP PRINT_STRING
StringDone:
    RET
PRINT_STRING ENDP

; Вывод символа из AL через видеослужбу BIOS, видеостраница 0.
PRINT_CHAR PROC NEAR
    MOV AH, 0Eh
    MOV BX, 0007h
    INT 10h
    RET
PRINT_CHAR ENDP

END MAIN
