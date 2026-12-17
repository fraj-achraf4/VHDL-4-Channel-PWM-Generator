-------------------------------------------------------------------------------
-- Project  : PROJET 72 - 4-channel PWM generator with programmable dead-time
-- File     : tb_pwm_channel_unit.vhd
--
-- Self-checking testbench for ONE channel (pwm_channel_unit).
--   Test 1  : reset (outputs and ack at 0, asynchronous reset)
--   Test 2  : nominal operation, period = 100, duty = 40, dead = 5
--   Test 6  : dynamic change of duty (40 -> 70) and double buffering
--   Test 3  : invalid duty (duty = 120 > period = 100)
--   Test 4  : excessive dead-time (2 * 50 >= 100)
--   Test 5  : duty smaller than dead-time (duty = 3, dead = 5)
--   Test 8  : enables (glob_en, ch_en) and configuration while disabled
--   Test 10 : pwm_out and pwm_n_out never '1' at the same time (monitor)
--
-- Simulation clock: 10 ns (simulation assumption).
-- Method: the stimulus process changes the inputs and checks the outputs
-- on the FALLING edge of the clock. At that moment, all signals are stable.
-- After a transfer, the first falling edge with update_ack = '1' is the
-- first tick (counter = 0) of the new configuration.
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_pwm_channel_unit is
end tb_pwm_channel_unit;

architecture sim of tb_pwm_channel_unit is

    component pwm_channel_unit is
        port (
            clk        : in  std_logic;
            rst_n      : in  std_logic;
            glob_en    : in  std_logic;
            ch_en      : in  std_logic;
            wr_en      : in  std_logic;
            period_in  : in  std_logic_vector(15 downto 0);
            duty_in    : in  std_logic_vector(15 downto 0);
            dead_in    : in  std_logic_vector(7 downto 0);
            pwm_out    : out std_logic;
            pwm_n_out  : out std_logic;
            update_ack : out std_logic;
            ch_err     : out std_logic
        );
    end component;

    constant CLK_PERIOD : time := 10 ns;

    signal clk        : std_logic := '0';
    signal rst_n      : std_logic := '0';
    signal glob_en    : std_logic := '0';
    signal ch_en      : std_logic := '0';
    signal wr_en      : std_logic := '0';
    signal period_in  : std_logic_vector(15 downto 0) := (others => '0');
    signal duty_in    : std_logic_vector(15 downto 0) := (others => '0');
    signal dead_in    : std_logic_vector(7 downto 0)  := (others => '0');
    signal pwm_out    : std_logic;
    signal pwm_n_out  : std_logic;
    signal update_ack : std_logic;
    signal ch_err     : std_logic;

    signal sim_done       : std_logic := '0';  -- stops the clock at the end
    signal overlap_errors : integer   := 0;    -- counted by the Test 10 monitor

begin

    ---------------------------------------------------------------------------
    -- Device under test
    ---------------------------------------------------------------------------
    dut : pwm_channel_unit
        port map (
            clk        => clk,
            rst_n      => rst_n,
            glob_en    => glob_en,
            ch_en      => ch_en,
            wr_en      => wr_en,
            period_in  => period_in,
            duty_in    => duty_in,
            dead_in    => dead_in,
            pwm_out    => pwm_out,
            pwm_n_out  => pwm_n_out,
            update_ack => update_ack,
            ch_err     => ch_err
        );

    ---------------------------------------------------------------------------
    -- Clock: 10 ns. It stops when sim_done = '1', so "run -all" ends.
    ---------------------------------------------------------------------------
    clk_proc : process
    begin
        while sim_done = '0' loop
            clk <= '0';
            wait for CLK_PERIOD / 2;
            clk <= '1';
            wait for CLK_PERIOD / 2;
        end loop;
        wait;
    end process;

    ---------------------------------------------------------------------------
    -- Test 10: monitor. Runs during the whole simulation.
    -- pwm_out and pwm_n_out must never be '1' at the same time.
    ---------------------------------------------------------------------------
    monitor_proc : process (pwm_out, pwm_n_out)
    begin
        if pwm_out = '1' and pwm_n_out = '1' then
            report "TEST 10 ERROR: pwm_out and pwm_n_out are both HIGH" severity error;
            overlap_errors <= overlap_errors + 1;
        end if;
    end process;

    ---------------------------------------------------------------------------
    -- Stimulus and checks
    ---------------------------------------------------------------------------
    stim_proc : process
        variable errors      : integer := 0;  -- total number of errors
        variable errors_old  : integer := 0;  -- errors before the current test
        variable exp_main    : std_logic;     -- expected pwm_out
        variable exp_comp    : std_logic;     -- expected pwm_n_out
        variable nb_main     : integer;       -- ticks with pwm_out = '1'
        variable nb_comp     : integer;       -- ticks with pwm_n_out = '1'
        variable nb_dead1    : integer;       -- ticks of the first dead zone
        variable nb_dead2    : integer;       -- ticks of the second dead zone
        variable timeout     : integer;
    begin
        -----------------------------------------------------------------------
        -- TEST 1: reset
        -----------------------------------------------------------------------
        report "TEST 1: reset";
        errors_old := errors;
        rst_n   <= '0';
        glob_en <= '0';
        ch_en   <= '0';
        wr_en   <= '0';
        for k in 0 to 4 loop
            wait until falling_edge(clk);
            if pwm_out /= '0' or pwm_n_out /= '0' or update_ack /= '0' or ch_err /= '0' then
                report "TEST 1 ERROR: outputs are not 0 during reset" severity error;
                errors := errors + 1;
            end if;
        end loop;
        -- Release reset BEFORE writing the configuration
        rst_n <= '1';
        wait until falling_edge(clk);
        if update_ack /= '0' then
            report "TEST 1 ERROR: update_ack is not 0 after reset" severity error;
            errors := errors + 1;
        end if;
        if errors = errors_old then
            report "TEST 1 (reset, synchronous part) PASSED";
        end if;

        -----------------------------------------------------------------------
        -- TEST 2: nominal operation, period = 100, duty = 40, dead = 5
        -- The configuration is written while the channel is disabled,
        -- so it is applied at once (no need to wait for a period end).
        -----------------------------------------------------------------------
        report "TEST 2: nominal PWM (period=100, duty=40, dead=5)";
        errors_old := errors;
        period_in <= std_logic_vector(to_unsigned(100, 16));
        duty_in   <= std_logic_vector(to_unsigned(40, 16));
        dead_in   <= std_logic_vector(to_unsigned(5, 8));
        wr_en     <= '1';
        wait until falling_edge(clk);        -- shadow registers loaded here
        wr_en     <= '0';
        if update_ack /= '0' then
            report "TEST 2 ERROR: update_ack too early" severity error;
            errors := errors + 1;
        end if;
        wait until falling_edge(clk);        -- transfer to active registers here
        if update_ack /= '1' then
            report "TEST 2 ERROR: no update_ack (channel disabled)" severity error;
            errors := errors + 1;
        end if;
        wait until falling_edge(clk);
        if update_ack /= '0' then
            report "TEST 2 ERROR: update_ack longer than one cycle" severity error;
            errors := errors + 1;
        end if;

        -- Start the channel. The counter is 0 now.
        glob_en <= '1';
        ch_en   <= '1';
        wait for 1 ns;
        if ch_err /= '0' then
            report "TEST 2 ERROR: ch_err = 1 for a valid configuration" severity error;
            errors := errors + 1;
        end if;

        nb_main  := 0;
        nb_comp  := 0;
        nb_dead1 := 0;
        nb_dead2 := 0;
        for k in 0 to 99 loop                -- k = value of the counter
            -- expected values (equations of the document)
            if k >= 5 and k < 40 then exp_main := '1'; else exp_main := '0'; end if;
            if k >= 45 and k < 100 then exp_comp := '1'; else exp_comp := '0'; end if;

            if pwm_out /= exp_main or pwm_n_out /= exp_comp then
                report "TEST 2 ERROR: wrong output at counter = " & integer'image(k) severity error;
                errors := errors + 1;
            end if;
            if update_ack /= '0' then
                report "TEST 2 ERROR: unexpected update_ack" severity error;
                errors := errors + 1;
            end if;

            -- measure the durations
            if pwm_out = '1' then nb_main := nb_main + 1; end if;
            if pwm_n_out = '1' then nb_comp := nb_comp + 1; end if;
            if pwm_out = '0' and pwm_n_out = '0' then
                if k < 40 then
                    nb_dead1 := nb_dead1 + 1;
                else
                    nb_dead2 := nb_dead2 + 1;
                end if;
            end if;
            wait until falling_edge(clk);
        end loop;

        report "TEST 2: main PWM HIGH = " & integer'image(nb_main)
             & " ticks, complementary HIGH = " & integer'image(nb_comp)
             & " ticks, dead zone 1 = " & integer'image(nb_dead1)
             & " ticks, dead zone 2 = " & integer'image(nb_dead2) & " ticks";
        if nb_main /= 35 or nb_comp /= 55 or nb_dead1 /= 5 or nb_dead2 /= 5 then
            report "TEST 2 ERROR: wrong durations" severity error;
            errors := errors + 1;
        end if;
        -- After 100 ticks the counter is back at 0: both outputs must be 0
        -- (start of the first dead zone of the next period).
        if pwm_out /= '0' or pwm_n_out /= '0' then
            report "TEST 2 ERROR: period length is not 100 ticks" severity error;
            errors := errors + 1;
        end if;
        if errors = errors_old then
            report "TEST 2 (nominal PWM) PASSED";
        end if;

        -----------------------------------------------------------------------
        -- TEST 6: dynamic change of duty during a period
        -- At counter = 20 we write duty = 70. The current period must keep
        -- duty = 40. The new duty is used from the next period.
        -----------------------------------------------------------------------
        report "TEST 6: dynamic duty change 40 -> 70 (double buffering)";
        errors_old := errors;
        for k in 0 to 99 loop
            if k >= 5 and k < 40 then exp_main := '1'; else exp_main := '0'; end if;
            if k >= 45 and k < 100 then exp_comp := '1'; else exp_comp := '0'; end if;
            if pwm_out /= exp_main or pwm_n_out /= exp_comp then
                report "TEST 6 ERROR: current period modified at counter = " & integer'image(k) severity error;
                errors := errors + 1;
            end if;
            if update_ack /= '0' then
                report "TEST 6 ERROR: update_ack before the end of the period" severity error;
                errors := errors + 1;
            end if;
            -- write the new duty in the middle of the period
            if k = 20 then
                duty_in <= std_logic_vector(to_unsigned(70, 16));
                wr_en   <= '1';
            end if;
            if k = 21 then
                wr_en   <= '0';
            end if;
            wait until falling_edge(clk);
        end loop;

        -- New period: counter = 0, the new configuration is active now
        nb_main := 0;
        nb_comp := 0;
        for k in 0 to 99 loop
            if k = 0 then
                if update_ack /= '1' then
                    report "TEST 6 ERROR: no update_ack at the period boundary" severity error;
                    errors := errors + 1;
                end if;
            else
                if update_ack /= '0' then
                    report "TEST 6 ERROR: update_ack is longer than one cycle" severity error;
                    errors := errors + 1;
                end if;
            end if;
            if k >= 5 and k < 70 then exp_main := '1'; else exp_main := '0'; end if;
            if k >= 75 and k < 100 then exp_comp := '1'; else exp_comp := '0'; end if;
            if pwm_out /= exp_main or pwm_n_out /= exp_comp then
                report "TEST 6 ERROR: wrong output with duty = 70 at counter = " & integer'image(k) severity error;
                errors := errors + 1;
            end if;
            if pwm_out = '1' then nb_main := nb_main + 1; end if;
            if pwm_n_out = '1' then nb_comp := nb_comp + 1; end if;
            wait until falling_edge(clk);
        end loop;
        report "TEST 6: new period, main PWM HIGH = " & integer'image(nb_main)
             & " ticks, complementary HIGH = " & integer'image(nb_comp) & " ticks";
        if nb_main /= 65 or nb_comp /= 25 then
            report "TEST 6 ERROR: wrong durations with duty = 70" severity error;
            errors := errors + 1;
        end if;
        if errors = errors_old then
            report "TEST 6 (double buffering) PASSED";
        end if;

        -----------------------------------------------------------------------
        -- TEST 3: invalid duty, period = 100, duty = 120, dead = 5
        -----------------------------------------------------------------------
        report "TEST 3: invalid duty (duty=120 > period=100)";
        errors_old := errors;
        period_in <= std_logic_vector(to_unsigned(100, 16));
        duty_in   <= std_logic_vector(to_unsigned(120, 16));
        dead_in   <= std_logic_vector(to_unsigned(5, 8));
        wr_en     <= '1';
        wait until falling_edge(clk);
        wr_en     <= '0';
        -- wait until the new configuration is active (end of period)
        timeout := 0;
        while update_ack /= '1' and timeout < 200 loop
            wait until falling_edge(clk);
            timeout := timeout + 1;
        end loop;
        if timeout = 200 then
            report "TEST 3 ERROR: configuration never applied" severity error;
            errors := errors + 1;
        end if;
        -- check during 150 ticks (more than one period)
        for k in 0 to 149 loop
            if ch_err /= '1' or pwm_out /= '0' or pwm_n_out /= '0' then
                report "TEST 3 ERROR: error not detected or outputs not 0" severity error;
                errors := errors + 1;
            end if;
            wait until falling_edge(clk);
        end loop;
        if errors = errors_old then
            report "TEST 3 (duty > period) PASSED";
        end if;

        -----------------------------------------------------------------------
        -- TEST 4: excessive dead-time, period = 100, duty = 40, dead = 50
        -----------------------------------------------------------------------
        report "TEST 4: excessive dead-time (2*50 >= 100)";
        errors_old := errors;
        duty_in <= std_logic_vector(to_unsigned(40, 16));
        dead_in <= std_logic_vector(to_unsigned(50, 8));
        wr_en   <= '1';
        wait until falling_edge(clk);
        wr_en   <= '0';
        timeout := 0;
        while update_ack /= '1' and timeout < 200 loop
            wait until falling_edge(clk);
            timeout := timeout + 1;
        end loop;
        if timeout = 200 then
            report "TEST 4 ERROR: configuration never applied" severity error;
            errors := errors + 1;
        end if;
        for k in 0 to 149 loop
            if ch_err /= '1' or pwm_out /= '0' or pwm_n_out /= '0' then
                report "TEST 4 ERROR: error not detected or outputs not 0" severity error;
                errors := errors + 1;
            end if;
            wait until falling_edge(clk);
        end loop;
        if errors = errors_old then
            report "TEST 4 (2 * dead >= period) PASSED";
        end if;

        -----------------------------------------------------------------------
        -- TEST 5: duty smaller than dead-time, period = 100, duty = 3, dead = 5
        -- Not an error. pwm_out stays at 0 during the whole period.
        -- pwm_n_out is '1' from 3 + 5 = 8 to 99.
        -----------------------------------------------------------------------
        report "TEST 5: duty smaller than dead-time (duty=3, dead=5)";
        errors_old := errors;
        duty_in <= std_logic_vector(to_unsigned(3, 16));
        dead_in <= std_logic_vector(to_unsigned(5, 8));
        wr_en   <= '1';
        wait until falling_edge(clk);
        wr_en   <= '0';
        timeout := 0;
        while update_ack /= '1' and timeout < 200 loop
            wait until falling_edge(clk);
            timeout := timeout + 1;
        end loop;
        if timeout = 200 then
            report "TEST 5 ERROR: configuration never applied" severity error;
            errors := errors + 1;
        end if;
        nb_main := 0;
        for k in 0 to 99 loop               -- counter = 0 .. 99
            if k >= 8 and k < 100 then exp_comp := '1'; else exp_comp := '0'; end if;
            if ch_err /= '0' then
                report "TEST 5 ERROR: ch_err = 1 (duty <= dead is not an error)" severity error;
                errors := errors + 1;
            end if;
            if pwm_out /= '0' then
                nb_main := nb_main + 1;
            end if;
            if pwm_n_out /= exp_comp then
                report "TEST 5 ERROR: wrong pwm_n_out at counter = " & integer'image(k) severity error;
                errors := errors + 1;
            end if;
            wait until falling_edge(clk);
        end loop;
        if nb_main /= 0 then
            report "TEST 5 ERROR: unwanted pulse on pwm_out" severity error;
            errors := errors + 1;
        end if;
        if errors = errors_old then
            report "TEST 5 (duty <= dead) PASSED";
        end if;

        -----------------------------------------------------------------------
        -- TEST 8 (one channel): enables
        --  a) glob_en = '0' -> outputs at 0, no error flag
        --  b) a configuration written while disabled is applied at once
        --  c) ch_en = '0' -> outputs at 0
        --  d) both enables at '1' -> normal PWM again, from counter = 0
        -----------------------------------------------------------------------
        report "TEST 8: global and channel enable (single channel)";
        errors_old := errors;
        glob_en <= '0';
        wait until falling_edge(clk);
        -- b) write period=100, duty=40, dead=5 while disabled
        duty_in <= std_logic_vector(to_unsigned(40, 16));
        dead_in <= std_logic_vector(to_unsigned(5, 8));
        wr_en   <= '1';
        wait until falling_edge(clk);
        wr_en   <= '0';
        wait until falling_edge(clk);
        if update_ack /= '1' then
            report "TEST 8 ERROR: configuration not applied at once while disabled" severity error;
            errors := errors + 1;
        end if;
        for k in 0 to 19 loop
            if pwm_out /= '0' or pwm_n_out /= '0' or ch_err /= '0' then
                report "TEST 8 ERROR: outputs not 0 with glob_en = 0" severity error;
                errors := errors + 1;
            end if;
            wait until falling_edge(clk);
        end loop;
        -- c) global enable on, channel enable off
        glob_en <= '1';
        ch_en   <= '0';
        for k in 0 to 19 loop
            wait until falling_edge(clk);
            if pwm_out /= '0' or pwm_n_out /= '0' or ch_err /= '0' then
                report "TEST 8 ERROR: outputs not 0 with ch_en = 0" severity error;
                errors := errors + 1;
            end if;
        end loop;
        -- d) both enables on: the counter starts again from 0
        ch_en <= '1';
        wait for 1 ns;
        for k in 0 to 99 loop
            if k >= 5 and k < 40 then exp_main := '1'; else exp_main := '0'; end if;
            if k >= 45 and k < 100 then exp_comp := '1'; else exp_comp := '0'; end if;
            if pwm_out /= exp_main or pwm_n_out /= exp_comp then
                report "TEST 8 ERROR: wrong output after enable at counter = " & integer'image(k) severity error;
                errors := errors + 1;
            end if;
            -- go out of the loop in the middle of the HIGH part (counter = 10)
            exit when k = 10;
            wait until falling_edge(clk);
        end loop;
        if errors = errors_old then
            report "TEST 8 (enables, single channel) PASSED";
        end if;

        -----------------------------------------------------------------------
        -- TEST 1 (second part): asynchronous reset
        -- pwm_out is '1' now (counter = 10). We set rst_n = '0' between two
        -- clock edges. The outputs must go to 0 WITHOUT a clock edge.
        -----------------------------------------------------------------------
        report "TEST 1: asynchronous reset in the middle of a clock cycle";
        errors_old := errors;
        if pwm_out /= '1' then
            report "TEST 1 ERROR: pwm_out should be 1 before the reset" severity error;
            errors := errors + 1;
        end if;
        wait for 2 ns;                       -- now 3 ns before the next rising edge
        rst_n <= '0';
        wait for 1 ns;                       -- still before the rising edge
        if pwm_out /= '0' or pwm_n_out /= '0' or update_ack /= '0' then
            report "TEST 1 ERROR: asynchronous reset does not work" severity error;
            errors := errors + 1;
        end if;
        if errors = errors_old then
            report "TEST 1 (asynchronous reset) PASSED";
        end if;
        glob_en <= '0';
        ch_en   <= '0';
        wait until falling_edge(clk);

        -----------------------------------------------------------------------
        -- Final result
        -----------------------------------------------------------------------
        wait until falling_edge(clk);
        errors := errors + overlap_errors;   -- add the Test 10 errors
        if overlap_errors = 0 then
            report "TEST 10 (no simultaneous HIGH outputs) PASSED";
        end if;
        if errors = 0 then
            report "==== tb_pwm_channel_unit: ALL TESTS PASSED ====";
        else
            report "==== tb_pwm_channel_unit: FAILED, number of errors = "
                 & integer'image(errors) & " ====" severity error;
        end if;
        sim_done <= '1';                     -- stop the clock: end of simulation
        wait;
    end process;

end sim;
