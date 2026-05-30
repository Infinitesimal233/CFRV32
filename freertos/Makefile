SHELL := cmd.exe

RISCV_PREFIX   := ..\riscv_mini_gcc\bin\riscv-none-embed
RISCV_GCC      := $(RISCV_PREFIX)-gcc
RISCV_OBJDUMP  := $(RISCV_PREFIX)-objdump

TARGET         := firmware

RISCV_ARCH     := rv32i
RISCV_ABI      := ilp32
RISCV_MODEL    := medlow

# ---- FreeRTOS Kernel sources ----
FREERTOS   := ..\FreeRTOS-Kernel
PORTABLE   := $(FREERTOS)\portable\GCC\RISC-V
MEMMANG    := $(FREERTOS)\portable\MemMang

FREERTOS_SRCS := $(FREERTOS)\tasks.c      \
                 $(FREERTOS)\queue.c      \
                 $(FREERTOS)\list.c       \
                 $(FREERTOS)\timers.c

PORT_SRCS     := $(PORTABLE)\port.c

ASM_SRCS       := crt0.S $(PORTABLE)\portASM.S
MAIN_SRC       ?= main.c
C_SRCS         := $(MAIN_SRC) $(FREERTOS_SRCS) $(PORT_SRCS) $(MEMMANG)\heap_4.c

# Simulation override: use lower CPU clock so ticks happen faster
# 5MHz CPU + 1000Hz tick = 5000 cycles per tick
# At 200MHz sim clock: 25us per tick (40x faster than real-time)
ifdef SIM
CFLAGS += -DconfigCPU_CLOCK_HZ=5000000UL
endif

LINKER_SCRIPT  := link.lds

INCLUDES  = -I.
INCLUDES += -I$(FREERTOS)\include
INCLUDES += -I$(PORTABLE)

CFLAGS  = -march=$(RISCV_ARCH) -mabi=$(RISCV_ABI) -mcmodel=$(RISCV_MODEL)
CFLAGS += -ffunction-sections -fdata-sections -fno-builtin
CFLAGS += -Os -Wall
CFLAGS += -DSIMULATION $(INCLUDES)

ASFLAGS = -march=$(RISCV_ARCH) -mabi=$(RISCV_ABI)
ASFLAGS += $(INCLUDES) -x assembler-with-cpp

LDFLAGS = -T $(LINKER_SCRIPT)
LDFLAGS += -Wl,--gc-sections,--print-memory-usage
LDFLAGS += -nostartfiles -nodefaultlibs -lc -lgcc

OBJS  = $(ASM_SRCS:.S=.o) $(C_SRCS:.c=.o)

all: $(TARGET).elf $(TARGET).dump

$(TARGET).elf: $(OBJS)
	$(RISCV_GCC) $(OBJS) $(CFLAGS) $(LDFLAGS) -o $@

$(TARGET).dump: $(TARGET).elf
	$(RISCV_OBJDUMP) -D $< > $@

%.o: %.S
	$(RISCV_GCC) $(ASFLAGS) -c -o $@ $<

%.o: %.c
	$(RISCV_GCC) $(CFLAGS) -c -o $@ $<

clean:
	-@del /Q /F *.o *.elf *.hex *.dump 2>NUL
	-@del /Q /F $(PORTABLE)\*.o 2>NUL
	-@del /Q /F $(FREERTOS)\*.o 2>NUL
	-@del /Q /F $(MEMMANG)\*.o 2>NUL
