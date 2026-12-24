import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge, Timer


def check_idle(dut):
    assert dut.status_reg.value == 0  # IDLE
    assert dut.pc.value == 0
    assert dut.write_reg.value == 0
    assert dut.read_reg.value == 0
    assert dut.dir_reg.value == 0
    assert dut.wait_buffer.value == 0
    assert dut.uo_out.value == 0
    assert dut.uio_out.value == 0
    assert dut.uio_oe.value == 0


@cocotb.test()
async def test_reset_and_idle(dut):
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 1
    cocotb.start_soon(Clock(dut.clk, 16_666, unit="ps").start(start_high=False))

    # Check asynchronous reset before the first rising edge.
    await Timer(1, unit="ns")
    dut.rst_n.value = 0
    await ReadOnly()
    check_idle(dut)

    await RisingEdge(dut.clk)
    await ReadOnly()
    check_idle(dut)

    await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    for _ in range(5):
        await RisingEdge(dut.clk)
        await ReadOnly()
        check_idle(dut)

@cocotb.test()
async def test_control_flow(dut):
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0

    cocotb.start_soon(
        Clock(dut.clk, 16_666, unit="ps").start(start_high=False)
    )

    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)

    # Load test program directly into instruction memory
    dut.instruction_mem[0].value = 0x00000
    dut.instruction_mem[1].value = 0x04003
    dut.instruction_mem[2].value = 0x04002
    dut.instruction_mem[3].value = 0x06000

    # Release reset and initialize execution
    dut.rst_n.value = 1
    dut.status_reg.value = 2  # RUNNING

    expected = [
        (1, 2),
        (3, 2),
        (3, 3),
        (3, 3),
        (3, 3)
    ]

    for expected_pc, expected_status in expected:
        await RisingEdge(dut.clk)
        await ReadOnly()

        assert int(dut.pc.value) == expected_pc
        assert int(dut.status_reg.value) == expected_status


@cocotb.test()
async def test_write_and_dir(dut):
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    cocotb.start_soon(Clock(dut.clk, 16_666, unit="ps").start(start_high=False))

    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)

    program = [
        0x0C001,  # DIR 0x01
        0x00001,  # WRITE 0x01
        0x00000,  # WRITE 0x00
        0x0C0FF,  # DIR 0xFF
        0x06000,  # HALT
    ]
    for address, word in enumerate(program):
        dut.instruction_mem[address].value = word

    running, halted = 2, 3
    dut.rst_n.value = 1
    dut.status_reg.value = running

    # Expected PC, status, output enables and output data after each rising edge.
    expected = [
        (1, running, 0x01, 0x00),
        (2, running, 0x01, 0x01),
        (3, running, 0x01, 0x00),
        (4, running, 0xFF, 0x00),
        (4, halted,  0xFF, 0x00),
        (4, halted,  0xFF, 0x00),  # Pins and PC hold after HALT.
    ]
    for cycle, (pc, status, oe, data) in enumerate(expected, start=1):
        await RisingEdge(dut.clk)
        await ReadOnly()

        assert dut.pc.value == pc, f"Cycle {cycle}: PC"
        assert dut.status_reg.value == status, f"Cycle {cycle}: status"
        assert dut.uio_oe.value == oe, f"Cycle {cycle}: output enables"
        assert dut.uio_out.value == data, f"Cycle {cycle}: output data"


@cocotb.test()
async def test_sample(dut):
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    cocotb.start_soon(Clock(dut.clk, 16_666, unit="ps").start(start_high=False))

    await RisingEdge(dut.clk)
    await ReadOnly()
    check_idle(dut)

    program = [
        0x08000,  # SAMPLE
        0x00001,  # WRITE 0x01
        0x08000,  # SAMPLE
        0x06000,  # HALT
    ]
    # Input before the rising edge, expected read_reg and PC after it.
    expected = [
        (0xA5, 0xA5, 1),
        (0x3C, 0xA5, 2),
        (0x3C, 0x3C, 3),
        (0xFF, 0x3C, 3),
    ]

    for cycle, (pins, sample, pc) in enumerate(expected, start=1):
        await FallingEdge(dut.clk)
        if cycle == 1:
            for address, word in enumerate(program):
                dut.instruction_mem[address].value = word
            dut.rst_n.value = 1
            dut.status_reg.value = 2  # RUNNING
        dut.uio_in.value = pins

        await RisingEdge(dut.clk)
        await ReadOnly()
        assert dut.read_reg.value == sample, f"Cycle {cycle}: read_reg"
        assert dut.pc.value == pc, f"Cycle {cycle}: PC"
        assert dut.dir_reg.value == 0, f"Cycle {cycle}: dir_reg"

@cocotb.test()
async def test_branch(dut):
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    cocotb.start_soon(Clock(dut.clk, 16_666, unit="ps").start(start_high=False))

    await RisingEdge(dut.clk)
    await ReadOnly()
    check_idle(dut)

    await FallingEdge(dut.clk)
    dut.uio_in.value = 0x04  # SAMPLE captures P2 high.

    program = [
        0x08000,  # SAMPLE
        0x0AA03,  # BRANCH P2, 1, 3 (taken)
        0x000FF,  # WRITE 0xFF (skipped)
        0x0A805,  # BRANCH P2, 0, 5 (not taken)
        0x00001,  # WRITE 0x01
        0x06000,  # HALT
    ]

    for address, word in enumerate(program):
        dut.instruction_mem[address].value = word

    dut.rst_n.value = 1
    dut.status_reg.value = 2  # RUNNING

    # Expected PC, write_reg and status after each execution edge.
    expected = [
        (1, 0x00, 2),  # SAMPLE
        (3, 0x00, 2),  # Skip WRITE 0xFF
        (4, 0x00, 2),  # Fall through to WRITE 0x01
        (5, 0x01, 2),  # WRITE 0x01
        (5, 0x01, 3),  # HALT
    ]
    for cycle, (pc, data, status) in enumerate(expected, start=1):
        if cycle == 2:
            # Both branches must use the stored sample even after P2 goes low.
            await FallingEdge(dut.clk)
            dut.uio_in.value = 0x00

        await RisingEdge(dut.clk)
        await ReadOnly()

        assert dut.read_reg.value == 0x04, f"Cycle {cycle}: read_reg"
        assert dut.pc.value == pc, f"Cycle {cycle}: PC"
        assert dut.write_reg.value == data, f"Cycle {cycle}: write_reg"
        assert dut.status_reg.value == status, f"Cycle {cycle}: status"


@cocotb.test()
@cocotb.parametrize(n=[0, 1, 2, 3, 521, 8191])
async def test_wait(dut, n):

    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0

    cocotb.start_soon(
        Clock(dut.clk, 16_666, unit="ps").start(start_high=False)
    )

    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)

    # Load parameterized test program
    dut.instruction_mem[0].value = 0x0C001  # DIR 1
    dut.instruction_mem[1].value = 0x00001  # WRITE 1
    dut.instruction_mem[2].value = 0x02000 | n  # WAIT N
    dut.instruction_mem[3].value = 0x00000  # WRITE 0
    dut.instruction_mem[4].value = 0x06000  # HALT

    dut.rst_n.value = 1
    dut.status_reg.value = 2

    async def check(pc, counter, output, status):
        await RisingEdge(dut.clk)
        await ReadOnly()

        assert int(dut.pc.value) == pc
        assert int(dut.wait_buffer.value) == counter
        assert int(dut.uio_out.value) == output
        assert int(dut.status_reg.value) == status
        assert int(dut.uio_oe.value) == 1

    await check(1, 0, 0, 2)  # DIR
    await check(2, 0, 1, 2)  # WRITE HIGH
    await check(3, n, 1, 2)  # WAIT loads counter

    for remaining in range(n - 1, -1, -1):
        await check(3, remaining, 1, 2)

    await check(4, 0, 0, 2)  # WRITE LOW
    await check(4, 0, 0, 3)  # HALT
    await check(4, 0, 0, 3)  # Remain halted