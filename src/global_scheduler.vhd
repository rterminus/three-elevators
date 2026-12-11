library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.elevator_pkg.all;

entity global_scheduler is
  port (
    clk   : in    std_logic;
    reset : in    std_logic;
    start : in    std_logic;

    ext_call_floor : in    floor_raw_t;
    ext_call_dir   : in    direction_t; -- DIR_UP / DIR_DOWN
    ext_call_valid : in    std_logic;

    elev_floor : in    floor_array_t;
    elev_dir   : in    dir_array_t;
    elev_state : in    state_array_t;

    elev_service_done : in    std_logic_vector(0 to NUM_ELEVATORS - 1);
    elev_serviced_flr : in    floor_array_t;
    elev_serviced_dir : in    dir_array_t;

    assign_floor : out   floor_array_t;
    assign_dir   : out   dir_array_t;
    assign_valid : out   std_logic_vector(0 to NUM_ELEVATORS - 1);

    pending_up_vec   : out   request_vector_t;
    pending_down_vec : out   request_vector_t;
    invalid_call_err : out   std_logic;
    done             : out   std_logic;

    -- Raw maintenance input blocks dispatch before the local FSM changes state.
    out_of_service   : in    std_logic_vector(0 to NUM_ELEVATORS - 1) := (others => '0')
  );
end entity global_scheduler;

architecture rtl of global_scheduler is

  -- internal constants
  constant max_age       : natural := 255;
  constant age_threshold : natural := 32;  -- anti-starvation threshold
  constant priority_stride : natural := MAX_FLOOR + 1;
  constant cost_inf        : natural := 3 * priority_stride; -- unavailable elevator

  -- defined range subtypes
  subtype age_t is integer range 0 to max_age;

  subtype cost_t is integer range 0 to cost_inf;

  type age_array_t is array(MIN_FLOOR to MAX_FLOOR) of age_t;

  type cost_array_t is array(0 to NUM_ELEVATORS - 1) of cost_t;

  type elev_req_array_t is array(0 to NUM_ELEVATORS - 1) of request_vector_t;

  -- PC FSM states
  type sched_state_t is (
    st_idle,
    st_scan,
    st_eval,
    st_assign
  );

  -- PO signals: lifecycle states
  signal r_pend_up          : request_vector_t;
  signal r_pend_down        : request_vector_t;
  signal r_assign_up        : request_vector_t;
  signal r_assign_down      : request_vector_t;
  signal r_elev_assign_up   : elev_req_array_t;
  signal r_elev_assign_down : elev_req_array_t;

  -- anti-starvation counters
  signal r_age_up   : age_array_t;
  signal r_age_down : age_array_t;

  -- candidate selections
  signal w_sel_found : std_logic;
  signal w_sel_floor : floor_valid_t;
  signal w_sel_dir   : direction_t;

  -- candidate locking registers
  signal r_cand_floor : floor_valid_t;
  signal r_cand_dir   : direction_t;

  -- cost calc
  signal w_cost         : cost_array_t;
  signal w_best_elev    : integer range 0 to NUM_ELEVATORS - 1;
  signal w_has_eligible : std_logic;

  -- output registers
  signal r_assign_floor : floor_array_t;
  signal r_assign_dir   : dir_array_t;
  signal r_assign_valid : std_logic_vector(0 to NUM_ELEVATORS - 1);
  signal r_invalid_err  : std_logic;

  -- status and control signals: PO <-> PC
  signal r_state, w_next_state : sched_state_t;
  signal st_has_unassigned     : std_logic;
  signal st_all_clear          : std_logic;

  signal cmd_inc_age       : std_logic;
  signal cmd_latch_cand    : std_logic;
  signal cmd_commit_assign : std_logic;

begin

  -- PO: request lifecycle and age counters
  p_po_requests : process (clk, reset) is

    variable v_pend_up          : request_vector_t;
    variable v_pend_down        : request_vector_t;
    variable v_assign_up        : request_vector_t;
    variable v_assign_down      : request_vector_t;
    variable v_elev_assign_up   : elev_req_array_t;
    variable v_elev_assign_down : elev_req_array_t;
    variable v_flr              : floor_valid_t;

  begin

    if (reset = '1') then
      r_pend_up          <= (others => '0');
      r_pend_down        <= (others => '0');
      r_assign_up        <= (others => '0');
      r_assign_down      <= (others => '0');
      r_elev_assign_up   <= (others => (others => '0'));
      r_elev_assign_down <= (others => (others => '0'));
      r_age_up           <= (others => 0);
      r_age_down         <= (others => 0);
      r_invalid_err      <= '0';
    elsif rising_edge(clk) then
      v_pend_up          := r_pend_up;
      v_pend_down        := r_pend_down;
      v_assign_up        := r_assign_up;
      v_assign_down      := r_assign_down;
      v_elev_assign_up   := r_elev_assign_up;
      v_elev_assign_down := r_elev_assign_down;
      r_invalid_err      <= '0';

      -- clear serviced calls owned by elevator e at serviced floor
      -- (clears both UP and DOWN independently if e owned opposite calls at the same floor)
      for e in 0 to NUM_ELEVATORS - 1 loop

        if (elev_service_done(e) = '1' and out_of_service(e) = '0') then
          v_flr := elev_serviced_flr(e);
          if (v_elev_assign_up(e)(v_flr) = '1') then
            v_pend_up(v_flr)           := '0';
            v_assign_up(v_flr)         := '0';
            v_elev_assign_up(e)(v_flr) := '0';
            r_age_up(v_flr)            <= 0;
          end if;
          if (v_elev_assign_down(e)(v_flr) = '1') then
            v_pend_down(v_flr)           := '0';
            v_assign_down(v_flr)         := '0';
            v_elev_assign_down(e)(v_flr) := '0';
            r_age_down(v_flr)            <= 0;
          end if;
        end if;

      end loop;

      -- Release ownership on the same edge that clears the cabin's external
      -- requests. The pending bits survive and can be dispatched again.
      for e in 0 to NUM_ELEVATORS - 1 loop

        if (out_of_service(e) = '1' or elev_state(e) = ST_OUT_OF_SERVICE) then
          for f in MIN_FLOOR to MAX_FLOOR loop

            if (v_elev_assign_up(e)(f) = '1') then
              v_elev_assign_up(e)(f) := '0';
              v_assign_up(f)         := '0';
            end if;

            if (v_elev_assign_down(e)(f) = '1') then
              v_elev_assign_down(e)(f) := '0';
              v_assign_down(f)         := '0';
            end if;

          end loop;
        end if;

      end loop;

      -- register new hall call
      if (ext_call_valid = '1') then
        if (is_valid_floor(ext_call_floor) and
            not ((ext_call_floor = MIN_FLOOR) and (ext_call_dir = DIR_DOWN)) and
            not ((ext_call_floor = MAX_FLOOR) and (ext_call_dir = DIR_UP)) and
            (ext_call_dir /= DIR_IDLE)) then
          if (ext_call_dir = DIR_UP) then
            v_pend_up(ext_call_floor) := '1';
          elsif (ext_call_dir = DIR_DOWN) then
            v_pend_down(ext_call_floor) := '1';
          end if;
        else
          r_invalid_err <= '1';
        end if;
      end if;

      -- lock assigned call to prevent duplicate dispatch and record owner elevator
      if ((cmd_commit_assign = '1') and (w_has_eligible = '1')) then
        if (r_cand_dir = DIR_UP) then
          v_assign_up(r_cand_floor)                   := '1';
          v_elev_assign_up(w_best_elev)(r_cand_floor) := '1';
          r_age_up(r_cand_floor)                      <= 0;
        elsif (r_cand_dir = DIR_DOWN) then
          v_assign_down(r_cand_floor)                   := '1';
          v_elev_assign_down(w_best_elev)(r_cand_floor) := '1';
          r_age_down(r_cand_floor)                      <= 0;
        end if;
      end if;

      -- increment anti-starvation counters under PC command
      if (cmd_inc_age = '1') then

        for f in MIN_FLOOR to MAX_FLOOR loop

          if ((v_pend_up(f) = '1') and (v_assign_up(f) = '0')) then
            if (r_age_up(f) < max_age) then
              r_age_up(f) <= r_age_up(f) + 1;
            end if;
          end if;

          if ((v_pend_down(f) = '1') and (v_assign_down(f) = '0')) then
            if (r_age_down(f) < max_age) then
              r_age_down(f) <= r_age_down(f) + 1;
            end if;
          end if;

        end loop;

      end if;

      r_pend_up          <= v_pend_up;
      r_pend_down        <= v_pend_down;
      r_assign_up        <= v_assign_up;
      r_assign_down      <= v_assign_down;
      r_elev_assign_up   <= v_elev_assign_up;
      r_elev_assign_down <= v_elev_assign_down;
    end if;

  end process p_po_requests;

  -- PO: candidate call selector (prioritizes aged calls >= age_threshold)
  p_po_select_call : process (r_pend_up, r_pend_down, r_assign_up, r_assign_down, r_age_up, r_age_down) is

    variable v_found : std_logic;
    variable v_floor : floor_valid_t;
    variable v_dir   : direction_t;

  begin

    v_found := '0';
    v_floor := 0;
    v_dir   := DIR_IDLE;

    -- pass 1: aged unassigned calls (anti-starvation)
    for f in MIN_FLOOR to MAX_FLOOR loop

      if ((v_found = '0') and (r_pend_up(f) = '1') and (r_assign_up(f) = '0') and (r_age_up(f) >= age_threshold)) then
        v_found := '1';
        v_floor := f;
        v_dir   := DIR_UP;
      elsif ((v_found = '0') and (r_pend_down(f) = '1') and (r_assign_down(f) = '0') and (r_age_down(f) >= age_threshold)) then
        v_found := '1';
        v_floor := f;
        v_dir   := DIR_DOWN;
      end if;

    end loop;

    -- pass 2: lowest-floor unassigned call
    if (v_found = '0') then

      for f in MIN_FLOOR to MAX_FLOOR loop

        if ((v_found = '0') and (r_pend_up(f) = '1') and (r_assign_up(f) = '0')) then
          v_found := '1';
          v_floor := f;
          v_dir   := DIR_UP;
        elsif ((v_found = '0') and (r_pend_down(f) = '1') and (r_assign_down(f) = '0')) then
          v_found := '1';
          v_floor := f;
          v_dir   := DIR_DOWN;
        end if;

      end loop;

    end if;

    w_sel_found       <= v_found;
    w_sel_floor       <= v_floor;
    w_sel_dir         <= v_dir;
    st_has_unassigned <= v_found;

  end process p_po_select_call;

  -- PO: candidate latch register
  p_po_cand_reg : process (clk, reset) is
  begin

    if (reset = '1') then
      r_cand_floor <= 0;
      r_cand_dir   <= DIR_IDLE;
    elsif rising_edge(clk) then
      if (cmd_latch_cand = '1') then
        r_cand_floor <= w_sel_floor;
        r_cand_dir   <= w_sel_dir;
      end if;
    end if;

  end process p_po_cand_reg;

  -- PO: cost evaluation and comparator (OOS block + E0 < E1 < E2 tie-break)
  p_po_cost_eval : process (elev_floor, elev_state, out_of_service,
                            r_cand_floor, r_cand_dir) is

    variable v_dist      : integer range 0 to MAX_FLOOR;
    variable v_cost_tmp  : cost_t;
    variable v_best_cost : cost_t;
    variable v_best_id   : integer range 0 to NUM_ELEVATORS - 1;
    variable v_eligible  : std_logic;

  begin

    v_best_cost := cost_inf;
    v_best_id   := 0;
    v_eligible  := '0';

    for e in 0 to NUM_ELEVATORS - 1 loop

      if (out_of_service(e) = '1' or elev_state(e) = ST_OUT_OF_SERVICE) then
        v_cost_tmp := cost_inf;
      else
        -- Equivalent to absolute distance, with nonnegative subtraction.
        if (elev_floor(e) >= r_cand_floor) then
          v_dist := elev_floor(e) - r_cand_floor;
        else
          v_dist := r_cand_floor - elev_floor(e);
        end if;

        -- The door states are stationary, even if elev_dir retains the
        -- previous travel direction. Like ST_IDLE, they have priority only
        -- when already at the call floor.
        if (v_dist = 0 and
            (elev_state(e) = ST_IDLE or elev_state(e) = ST_DOOR_OPENING or
             elev_state(e) = ST_DOOR_OPEN or elev_state(e) = ST_DOOR_CLOSING)) then
          v_cost_tmp := v_dist;
        elsif ((elev_state(e) = ST_MOVING_UP and r_cand_dir = DIR_UP and
                elev_floor(e) <= r_cand_floor) or
               (elev_state(e) = ST_MOVING_DOWN and r_cand_dir = DIR_DOWN and
                elev_floor(e) >= r_cand_floor)) then
          v_cost_tmp := priority_stride + v_dist;
        else
          v_cost_tmp := 2 * priority_stride + v_dist;
        end if;
      end if;

      w_cost(e) <= v_cost_tmp;

      -- strict '<' preserves E0 < E1 < E2 priority on ties
      if (v_cost_tmp < v_best_cost) then
        v_best_cost := v_cost_tmp;
        v_best_id   := e;
        v_eligible  := '1';
      end if;

    end loop;

    w_best_elev    <= v_best_id;
    w_has_eligible <= v_eligible;

  end process p_po_cost_eval;

  -- PO: assignment output registers
  p_po_outputs : process (clk, reset) is
  begin

    if (reset = '1') then
      r_assign_floor <= (others => 0);
      r_assign_dir   <= (others => DIR_IDLE);
      r_assign_valid <= (others => '0');
    elsif rising_edge(clk) then
      r_assign_valid <= (others => '0'); -- 1-cycle pulse
      if ((cmd_commit_assign = '1') and (w_has_eligible = '1')) then
        r_assign_floor(w_best_elev) <= r_cand_floor;
        r_assign_dir(w_best_elev)   <= r_cand_dir;
        r_assign_valid(w_best_elev) <= '1';
      end if;
    end if;

  end process p_po_outputs;

  -- PC: FSM state register
  p_pc_state_reg : process (clk, reset) is
  begin

    if (reset = '1') then
      r_state <= st_idle;
    elsif rising_edge(clk) then
      r_state <= w_next_state;
    end if;

  end process p_pc_state_reg;

  -- PC: FSM next-state and control outputs
  p_pc_next_state : process (r_state, start, st_has_unassigned) is
  begin

    w_next_state      <= r_state;
    cmd_inc_age       <= '0';
    cmd_latch_cand    <= '0';
    cmd_commit_assign <= '0';

    case r_state is

      when st_idle =>

        if ((start = '1') and (st_has_unassigned = '1')) then
          w_next_state <= st_scan;
        end if;

      when st_scan =>

        cmd_inc_age    <= '1';
        cmd_latch_cand <= '1';
        w_next_state   <= st_eval;

      when st_eval =>

        w_next_state <= st_assign;

      when st_assign =>

        cmd_commit_assign <= '1';
        w_next_state      <= st_idle;

    end case;

  end process p_pc_next_state;

  -- output port mapping
  assign_floor     <= r_assign_floor;
  assign_dir       <= r_assign_dir;
  assign_valid     <= r_assign_valid;
  pending_up_vec   <= r_pend_up;
  pending_down_vec <= r_pend_down;
  invalid_call_err <= r_invalid_err;

  st_all_clear <= '1' when (r_pend_up = (r_pend_up'range => '0')) and
                           (r_pend_down = (r_pend_down'range => '0')) else
                  '0';
  done         <= '1' when (r_state = st_idle) and (st_all_clear = '1') else
                  '0';

end architecture rtl;
