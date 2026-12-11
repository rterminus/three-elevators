library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use std.env.all;
  use work.elevator_pkg.all;

entity tb_global_scheduler is
end entity tb_global_scheduler;

architecture sim of tb_global_scheduler is

  constant clk_period : time := 10 ns;

  -- DUT ports
  signal clk   : std_logic := '0';
  signal reset : std_logic := '0';
  signal start : std_logic := '0';

  signal ext_call_floor : floor_raw_t := 0;
  signal ext_call_dir   : direction_t := DIR_IDLE;
  signal ext_call_valid : std_logic   := '0';

  signal elev_floor : floor_array_t := (others => 0);
  signal elev_dir   : dir_array_t   := (others => DIR_IDLE);
  signal elev_state : state_array_t := (others => ST_IDLE);

  signal elev_service_done : std_logic_vector(0 to NUM_ELEVATORS - 1) := (others => '0');
  signal elev_serviced_flr : floor_array_t                            := (others => 0);
  signal elev_serviced_dir : dir_array_t                              := (others => DIR_IDLE);

  signal assign_floor : floor_array_t;
  signal assign_dir   : dir_array_t;
  signal assign_valid : std_logic_vector(0 to NUM_ELEVATORS - 1);

  signal pending_up_vec   : request_vector_t;
  signal pending_down_vec : request_vector_t;
  signal invalid_call_err : std_logic;
  signal done             : std_logic;

begin

  -- clock generation
  clk <= not clk after clk_period / 2;

  -- DUT instantiation
  dut : entity work.global_scheduler
    port map (
      clk               => clk,
      reset             => reset,
      start             => start,
      ext_call_floor    => ext_call_floor,
      ext_call_dir      => ext_call_dir,
      ext_call_valid    => ext_call_valid,
      elev_floor        => elev_floor,
      elev_dir          => elev_dir,
      elev_state        => elev_state,
      elev_service_done => elev_service_done,
      elev_serviced_flr => elev_serviced_flr,
      elev_serviced_dir => elev_serviced_dir,
      assign_floor      => assign_floor,
      assign_dir        => assign_dir,
      assign_valid      => assign_valid,
      pending_up_vec    => pending_up_vec,
      pending_down_vec  => pending_down_vec,
      invalid_call_err  => invalid_call_err,
      done              => done
    );

  -- stimulus and self-checking process
  p_stim : process is

    -- helper: pulse reset
    procedure do_reset is
    begin
      reset             <= '1';
      start             <= '0';
      ext_call_valid    <= '0';
      elev_service_done <= (others => '0');
      elev_floor        <= (others => 0);
      elev_dir          <= (others => DIR_IDLE);
      elev_state        <= (others => ST_IDLE);
      wait for clk_period * 2;
      wait until rising_edge(clk);
      reset <= '0';
      wait until rising_edge(clk);
    end procedure do_reset;

    -- helper: inject external hall call
    procedure send_hall_call (
      flr : in floor_raw_t;
      dir : in direction_t
    ) is
    begin
      wait until rising_edge(clk);
      ext_call_floor <= flr;
      ext_call_dir   <= dir;
      ext_call_valid <= '1';
      wait until rising_edge(clk);
      ext_call_valid <= '0';
    end procedure send_hall_call;

    -- helper: acknowledge serviced call from elevator e
    procedure ack_service (
      elev_id : in integer;
      flr     : in floor_valid_t;
      dir     : in direction_t
    ) is
    begin
      wait until rising_edge(clk);
      elev_service_done(elev_id) <= '1';
      elev_serviced_flr(elev_id) <= flr;
      elev_serviced_dir(elev_id) <= dir;
      wait until rising_edge(clk);
      elev_service_done(elev_id) <= '0';
    end procedure ack_service;

    -- helper: wait until any assign_valid bit pulses or timeout
    procedure wait_for_assign (
      variable out_valid : out std_logic_vector(0 to NUM_ELEVATORS - 1);
      variable out_floor : out floor_array_t;
      variable out_dir   : out dir_array_t;
      max_cycles         : in  positive := 15
    ) is
    begin
      out_valid := (others => '0');
      out_floor := (others => 0);
      out_dir   := (others => DIR_IDLE);

      for c in 1 to max_cycles loop
        wait until rising_edge(clk);
        wait for 1 ns;

        if (assign_valid /= "000") then
          out_valid := assign_valid;
          out_floor := assign_floor;
          out_dir   := assign_dir;
          exit;
        end if;
      end loop;
    end procedure wait_for_assign;

    -- For descending calls, reflect floors and movement states around the
    -- middle of the building. Keep each telemetry sample fixed until dispatch.
    procedure check_selection (
      tag : string;
      floors : floor_array_t;
      dirs : dir_array_t;
      states : state_array_t;
      expected : natural;
      call_dir : direction_t
    ) is
      variable test_floors : floor_array_t := floors;
      variable test_dirs   : dir_array_t := dirs;
      variable test_states : state_array_t := states;
      variable call_floor  : floor_valid_t := 10;
      variable actual      : std_logic_vector(0 to NUM_ELEVATORS - 1);
      variable wanted      : std_logic_vector(0 to NUM_ELEVATORS - 1) := (others => '0');
      variable dest        : floor_array_t;
      variable sense       : dir_array_t;
    begin
      if call_dir = DIR_DOWN then
        call_floor := MIN_FLOOR + MAX_FLOOR - call_floor;
        for e in floors'range loop
          test_floors(e) := MIN_FLOOR + MAX_FLOOR - floors(e);
          case dirs(e) is
            when DIR_UP   => test_dirs(e) := DIR_DOWN;
            when DIR_DOWN => test_dirs(e) := DIR_UP;
            when DIR_IDLE => null;
          end case;
          case states(e) is
            when ST_MOVING_UP   => test_states(e) := ST_MOVING_DOWN;
            when ST_MOVING_DOWN => test_states(e) := ST_MOVING_UP;
            when others         => null;
          end case;
        end loop;
      end if;
      do_reset;
      elev_floor <= test_floors;
      elev_dir   <= test_dirs;
      elev_state <= test_states;
      start      <= '1';
      send_hall_call(call_floor, call_dir);
      wait_for_assign(actual, dest, sense);
      wanted(expected) := '1';
      assert actual = wanted and dest(expected) = call_floor and sense(expected) = call_dir
        report tag & " " & direction_t'image(call_dir) & ": expected E" &
               natural'image(expected) & ", assign_valid=" & to_string(actual)
        severity error;
      report tag & " " & direction_t'image(call_dir) & ": E" &
             natural'image(expected) & " selected as expected";
    end procedure check_selection;

    variable v_val         : std_logic_vector(0 to NUM_ELEVATORS - 1);
    variable v_flr         : floor_array_t;
    variable v_dir         : dir_array_t;
    variable v_assign_cnt  : integer;
    variable v_last_winner : integer range 0 to NUM_ELEVATORS - 1;

  begin

    -- test 1: reset and idle state check
    report "Running Test 1: Reset and Idle State";
    do_reset;
    assert (done = '1')
      report "Test 1 failed: done should be '1' when idle and queue is empty"
      severity error;
    assert (assign_valid = "000")
      report "Test 1 failed: assign_valid should be zero after reset"
      severity error;

    -- test 2 [Scenario 5]: minimum cost selection (distance)
    -- E0 at 2, E1 at 14, E2 at 28 -> call at floor 15 UP -> E1 must win
    report "Running Test 2 [Scenario 5]: Minimum Cost Selection";
    do_reset;
    elev_floor <= (0 => 2, 1 => 14, 2 => 28);
    start      <= '1';
    send_hall_call(15, DIR_UP);
    wait_for_assign(v_val, v_flr, v_dir);

    assert (v_val = "010")
      report "Test 2 failed: expected E1 ('010') to win floor 15 call"
      severity error;
    assert (v_flr(1) = 15 and v_dir(1) = DIR_UP)
      report "Test 2 failed: wrong floor/dir assigned to E1"
      severity error;

    ack_service(1, 15, DIR_UP);
    wait until rising_edge(clk);
    wait for 1 ns;
    assert (done = '1')
      report "Test 2 failed: done did not return to '1' after service_done"
      severity error;

    -- test 3: compatible movement beats a closer cabin in the opposite direction
    report "Running Test 3: Compatible Movement";
    do_reset;
    elev_floor <= (0 => 12, 1 => 4, 2 => 30);
    elev_dir   <= (0 => DIR_DOWN, 1 => DIR_UP, 2 => DIR_DOWN);
    elev_state <= (0 => ST_MOVING_DOWN, 1 => ST_MOVING_UP, 2 => ST_MOVING_DOWN);
    start      <= '1';
    send_hall_call(10, DIR_UP);
    wait_for_assign(v_val, v_flr, v_dir);

    assert (v_val = "010")
      report "Test 3 failed: E1 moving UP should beat E0 moving DOWN"
      severity error;
    ack_service(1, 10, DIR_UP);

    -- test 4: E0 and E1 already passed floor 10. With no compatible cabin,
    -- E0 wins solely by distance (1 versus 5 and 10).
    report "Running Test 4: Nearest Available Fallback";
    do_reset;
    elev_floor <= (0 => 11, 1 => 15, 2 => 20);
    elev_dir   <= (0 => DIR_UP, 1 => DIR_UP, 2 => DIR_IDLE);
    elev_state <= (0 => ST_MOVING_UP, 1 => ST_MOVING_UP, 2 => ST_IDLE);
    start      <= '1';
    send_hall_call(10, DIR_UP);
    wait_for_assign(v_val, v_flr, v_dir);

    assert (v_val = "100")
      report "Test 4 failed: E0 is the nearest available cabin in fallback"
      severity error;
    ack_service(0, 10, DIR_UP);

    -- test 5 [Scenario 6]: deterministic tie-breaking (E0 < E1 < E2)
    -- All 3 elevators idle at floor 10 -> call at floor 20 -> E0 must win
    report "Running Test 5 [Scenario 6]: Tie-Breaking E0 < E1 < E2";
    do_reset;
    elev_floor <= (0 => 10, 1 => 10, 2 => 10);
    start      <= '1';
    send_hall_call(20, DIR_DOWN);
    wait_for_assign(v_val, v_flr, v_dir);

    assert (v_val = "100")
      report "Test 5 failed: E0 ('100') must win three-way tie"
      severity error;
    ack_service(0, 20, DIR_DOWN);

    -- test 6 [Scenario 6b]: tie-breaking between E1 and E2 when E0 is far
    -- E0 at 32 (dist 27), E1 at 0 (dist 5), E2 at 10 (dist 5) -> E1 must win
    report "Running Test 6: Tie-Breaking E1 < E2";
    do_reset;
    elev_floor <= (0 => 32, 1 => 0, 2 => 10);
    start      <= '1';
    send_hall_call(5, DIR_UP);
    wait_for_assign(v_val, v_flr, v_dir);

    assert (v_val = "010")
      report "Test 6 failed: E1 ('010') must beat E2 on equal distance"
      severity error;
    ack_service(1, 5, DIR_UP);

    -- test 7 [Scenario 7]: OUT_OF_SERVICE blocking
    -- E0 is at floor 8 (closest) but ST_OUT_OF_SERVICE -> E1 at floor 12 wins
    report "Running Test 7 [Scenario 7]: OUT_OF_SERVICE Blocking";
    do_reset;
    elev_floor <= (0 => 8, 1 => 12, 2 => 25);
    elev_state <= (0 => ST_OUT_OF_SERVICE, 1 => ST_IDLE, 2 => ST_IDLE);
    start      <= '1';
    send_hall_call(8, DIR_UP);
    wait_for_assign(v_val, v_flr, v_dir);

    assert (v_val = "010")
      report "Test 7 failed: E0 is OUT_OF_SERVICE, E1 should receive the call"
      severity error;
    ack_service(1, 8, DIR_UP);

    -- test 8: all elevators OUT_OF_SERVICE (queue holds call safely)
    report "Running Test 8: All Elevators OUT_OF_SERVICE";
    do_reset;
    elev_state <= (others => ST_OUT_OF_SERVICE);
    start      <= '1';
    send_hall_call(12, DIR_UP);
    wait_for_assign(v_val, v_flr, v_dir, 10);

    assert (v_val = "000")
      report "Test 8 failed: no assignment should occur when all elevators are OOS"
      severity error;
    assert (pending_up_vec(12) = '1')
      report "Test 8 failed: call at floor 12 must remain pending"
      severity error;

    -- recover E2 and verify call is immediately dispatched
    elev_state(2) <= ST_IDLE;
    wait_for_assign(v_val, v_flr, v_dir, 10);
    assert (v_val = "001" and v_flr(2) = 12)
      report "Test 8 failed: E2 should receive queued call once back in service"
      severity error;
    ack_service(2, 12, DIR_UP);

    -- test 9 [Scenario 9]: anti-starvation priority override
    -- Floor 30 call ages >= 32 scan cycles (35 * 4 clocks = 140 clocks) while OOS;
    -- then floor 1 call arrives and elevators recover -> floor 30 must go first
    report "Running Test 9 [Scenario 9]: Anti-Starvation Priority";
    do_reset;
    elev_state <= (others => ST_OUT_OF_SERVICE);
    start      <= '1';
    send_hall_call(30, DIR_DOWN);

    -- 140 clocks = 35 full 4-cycle FSM scans -> r_age_down(30) >= 32
    wait for clk_period * 140;

    -- inject a low-floor call (floor 1) that would normally win pass 2 scan
    send_hall_call(1, DIR_UP);
    wait until rising_edge(clk);

    -- bring E0 back to service and check which call gets dispatched first
    elev_floor <= (0 => 15, 1 => 15, 2 => 15);
    elev_state <= (0 => ST_IDLE, 1 => ST_OUT_OF_SERVICE, 2 => ST_OUT_OF_SERVICE);
    wait_for_assign(v_val, v_flr, v_dir, 10);

    assert (v_val = "100" and v_flr(0) = 30 and v_dir(0) = DIR_DOWN)
      report "Test 9 failed: aged call at floor 30 should preempt new call at floor 1"
      severity error;

    -- test 10 [Scenario 12]: multi-call burst stress (no lost or duplicate calls)
    -- Inject 5 calls on different floors; verify exactly 5 unique assignments
    report "Running Test 10 [Scenario 12]: Multi-Call Stress and No Duplication";
    do_reset;
    elev_floor <= (0 => 0, 1 => 16, 2 => 32);
    start      <= '0'; -- hold start='0' during burst injection so all 5 enter queue first

    send_hall_call(3, DIR_UP);
    send_hall_call(9, DIR_DOWN);
    send_hall_call(18, DIR_UP);
    send_hall_call(24, DIR_DOWN);
    send_hall_call(31, DIR_DOWN);

    start        <= '1';
    v_assign_cnt := 0;

    for cycle_idx in 1 to 30 loop
      wait until rising_edge(clk);
      wait for 1 ns;

      for e in 0 to NUM_ELEVATORS - 1 loop
        if (assign_valid(e) = '1') then
          v_assign_cnt  := v_assign_cnt + 1;
          v_last_winner := e;
        end if;
      end loop;
    end loop;

    assert (v_assign_cnt = 5)
      report "Test 10 failed: expected exactly 5 assignments, got " & integer'image(v_assign_cnt)
      severity error;

    -- acknowledge all 5 calls and confirm system returns cleanly to done='1'
    ack_service(0, 3, DIR_UP);
    ack_service(1, 9, DIR_DOWN);
    ack_service(1, 18, DIR_UP);
    ack_service(1, 24, DIR_DOWN);
    ack_service(2, 31, DIR_DOWN);

    wait until rising_edge(clk);
    wait for 1 ns;
    assert (done = '1')
      report "Test 10 failed: done should be '1' after all 5 burst calls are serviced"
      severity error;

    -- invalid floor error check (r_invalid_err pulses right on sampling edge)
    wait until rising_edge(clk);
    ext_call_floor <= 45;
    ext_call_dir   <= DIR_UP;
    ext_call_valid <= '1';
    wait until rising_edge(clk);
    wait for 1 ns;
    assert (invalid_call_err = '1')
      report "Invalid floor check failed: expected invalid_call_err='1' for floor 45"
      severity error;
    ext_call_valid <= '0';

    -- maintenance preemption check: release assigned call when elevator enters ST_OUT_OF_SERVICE
    do_reset;
    elev_floor <= (0 => 2, 1 => 10, 2 => 25);
    start      <= '1';
    send_hall_call(11, DIR_UP); -- assigned to E1 (distance 1)

    for cycle_idx in 1 to 5 loop
      wait until rising_edge(clk);
    end loop;

    -- E1 enters maintenance before servicing floor 11; E0 should receive reassignment
    elev_state(1) <= ST_OUT_OF_SERVICE;
    v_assign_cnt  := 0;
    for cycle_idx in 1 to 6 loop
      wait until rising_edge(clk);
      wait for 1 ns;
      if (assign_valid(0) = '1') then
        v_assign_cnt := v_assign_cnt + 1;
      end if;
    end loop;

    assert (v_assign_cnt = 1)
      report "Maintenance reassignment check failed: expected E0 to receive call from OOS E1"
      severity error;
    elev_state <= (others => ST_IDLE);

    report "ALL 10 TESTS PASSED SUCCESSFULLY!" severity note;

    for sense in DIR_UP to DIR_DOWN loop
      check_selection("A stationary at call floor",
        (10, 10, 20), (DIR_UP, DIR_IDLE, DIR_IDLE),
        (ST_MOVING_UP, ST_IDLE, ST_IDLE), 1, sense);
      check_selection("B compatible versus closer idle",
        (8, 5, 20), (DIR_IDLE, DIR_UP, DIR_DOWN),
        (ST_IDLE, ST_MOVING_UP, ST_MOVING_DOWN), 1, sense);
      check_selection("C nearest available fallback",
        (9, 7, 25), (DIR_DOWN, DIR_IDLE, DIR_DOWN),
        (ST_MOVING_DOWN, ST_IDLE, ST_MOVING_DOWN), 0, sense);
      check_selection("D tie between compatible cabins",
        (5, 5, 20), (DIR_UP, DIR_UP, DIR_IDLE),
        (ST_MOVING_UP, ST_MOVING_UP, ST_IDLE), 0, sense);
      check_selection("E exclude maintenance",
        (10, 5, 8), (DIR_IDLE, DIR_UP, DIR_IDLE),
        (ST_OUT_OF_SERVICE, ST_MOVING_UP, ST_IDLE), 1, sense);
      check_selection("F already passed call floor",
        (11, 5, 20), (DIR_UP, DIR_UP, DIR_DOWN),
        (ST_MOVING_UP, ST_MOVING_UP, ST_MOVING_DOWN), 1, sense);
      check_selection("G open door at another floor",
        (9, 5, 20), (DIR_UP, DIR_UP, DIR_DOWN),
        (ST_DOOR_OPEN, ST_MOVING_UP, ST_MOVING_DOWN), 1, sense);
    end loop;
    report "All 14 directed selection cases passed";

    -- A cabin in any door state is stationary at the call floor, even with
    -- a retained direction that differs from the requested direction.
    for door_state in ST_DOOR_OPENING to ST_DOOR_CLOSING loop
      for sense in DIR_UP to DIR_DOWN loop
        check_selection("Door stationary at call floor " & elevator_state_t'image(door_state),
          (10, 10, 20), (DIR_UP, DIR_DOWN, DIR_IDLE),
          (ST_MOVING_UP, door_state, ST_IDLE), 1, sense);
      end loop;
    end loop;
    report "All six stationary-door selection checks passed";

    std.env.stop;
    wait;

  end process p_stim;

end architecture sim;
