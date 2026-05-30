SHELL := cmd.exe

RISCV_PREFIX   := ..\riscv_mini_gcc\bin\riscv-none-embed
RISCV_GCC      := $(RISCV_PREFIX)-gcc
RISCV_OBJDUMP  := $(RISCV_PREFIX)-objdump

TARGET         := firmware

RISCV_ARCH     := rv32i
RISCV_ABI      := ilp32
RISCV_MODEL    := medlow

ASM_SRCS       := crt0.S
C_SRCS         := main.c

LINKER_SCRIPT  := link.lds

CFLAGS  = -march=$(RISCV_ARCH) -mabi=$(RISCV_ABI) -mcmodel=$(RISCV_MODEL)
CFLAGS += -ffunction-sections -fdata-sections -fno-builtin
CFLAGS += -O2 -Wall
CFLAGS += -DSIMULATION -I.

LDFLAGS = -T $(LINKER_SCRIPT)
LDFLAGS += -Wl,--gc-sections,--print-memory-usage
LDFLAGS += -nostartfiles
LDFLAGS += -nodefaultlibs
LDFLAGS += -lc -lgcc

OBJS  = $(ASM_SRCS:.S=.o) $(C_SRCS:.c=.o)

all: $(TARGET).elf $(TARGET).dump

$(TARGET).elf: $(OBJS)
	$(RISCV_GCC) $(OBJS) $(CFLAGS) $(LDFLAGS) -o $@

$(TARGET).dump: $(TARGET).elf
	$(RISCV_OBJDUMP) -D $< > $@

%.o: %.S
	$(RISCV_GCC) $(CFLAGS) -c -o $@ $<

%.o: %.c
	$(RISCV_GCC) $(CFLAGS) -c -o $@ $<

clean:
	-@del /Q /F *.o *.elf *.hex *.dump 2>NUL
