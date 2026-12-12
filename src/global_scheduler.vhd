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
    ext_call_dir   : in    direction_t; -- Sentidos válidos para chamadas externas.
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

    -- A manutenção exclui a cabine antes que a FSM local mude de estado.
    out_of_service   : in    std_logic_vector(0 to NUM_ELEVATORS - 1) := (others => '0')
  );
end entity global_scheduler;

architecture rtl of global_scheduler is

  -- Constantes do escalonador.
  constant max_age       : natural := 255;
  constant age_threshold : natural := 32;  -- Limiar de idade em varreduras.
  constant priority_stride : natural := MAX_FLOOR + 1;
  constant cost_inf        : natural := 3 * priority_stride; -- Custo reservado a cabines indisponíveis.

  subtype age_t is integer range 0 to max_age;

  subtype cost_t is integer range 0 to cost_inf;

  type age_array_t is array(MIN_FLOOR to MAX_FLOOR) of age_t;

  type cost_array_t is array(0 to NUM_ELEVATORS - 1) of cost_t;

  type elev_req_array_t is array(0 to NUM_ELEVATORS - 1) of request_vector_t;

  -- Estados da FSM global.
  type sched_state_t is (
    st_idle,
    st_scan,
    st_eval,
    st_assign
  );

  -- PO: pendências, atribuições e propriedade por cabine.
  signal r_pend_up          : request_vector_t;
  signal r_pend_down        : request_vector_t;
  signal r_assign_up        : request_vector_t;
  signal r_assign_down      : request_vector_t;
  signal r_elev_assign_up   : elev_req_array_t;
  signal r_elev_assign_down : elev_req_array_t;

  -- Idade das chamadas pendentes sem atribuição.
  signal r_age_up   : age_array_t;
  signal r_age_down : age_array_t;

  signal w_sel_found : std_logic;
  signal w_sel_floor : floor_valid_t;
  signal w_sel_dir   : direction_t;

  signal r_cand_floor : floor_valid_t;
  signal r_cand_dir   : direction_t;

  signal w_cost         : cost_array_t;
  signal w_best_elev    : integer range 0 to NUM_ELEVATORS - 1;
  signal w_has_eligible : std_logic;

  signal r_assign_floor : floor_array_t;
  signal r_assign_dir   : dir_array_t;
  signal r_assign_valid : std_logic_vector(0 to NUM_ELEVATORS - 1);
  signal r_invalid_err  : std_logic;

  -- Comandos da PC e sinais de condição da PO.
  signal r_state, w_next_state : sched_state_t;
  signal st_has_unassigned     : std_logic;
  signal st_all_clear          : std_logic;

  signal cmd_inc_age       : std_logic;
  signal cmd_latch_cand    : std_logic;
  signal cmd_commit_assign : std_logic;

begin

  -- PO: registra chamadas, atribuições, confirmações e idade. O reset é assíncrono.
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

      -- A confirmação baixa cada sentido que pertence à cabine no andar atendido.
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

      -- Na mesma borda em que a PO local limpa as atribuições externas,
      -- o escalonador libera a propriedade e mantém as chamadas pendentes.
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

      -- Valida o andar e o sentido antes de registrar a chamada.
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

      -- Registra a cabine proprietária para impedir nova atribuição da mesma chamada.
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

      -- A idade avança por varredura sob comando da PC.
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

  -- PO: seleciona a chamada a despachar.
  p_po_select_call : process (r_pend_up, r_pend_down, r_assign_up, r_assign_down, r_age_up, r_age_down) is

    variable v_found : std_logic;
    variable v_floor : floor_valid_t;
    variable v_dir   : direction_t;

  begin

    v_found := '0';
    v_floor := 0;
    v_dir   := DIR_IDLE;

    -- Primeira varredura: chamadas sem atribuição que atingiram o limiar de idade.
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

    -- Sem chamada envelhecida, seleciona o menor andar pendente sem atribuição.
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

  -- PO: fixa a candidata durante a avaliação e o despacho.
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

  -- PO: calcula C = 33p + d, em que p é o nível de prioridade e d é a distância.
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
        -- Calcula a distância com uma subtração de resultado não negativo.
        if (elev_floor(e) >= r_cand_floor) then
          v_dist := elev_floor(e) - r_cand_floor;
        else
          v_dist := r_cand_floor - elev_floor(e);
        end if;

        -- Nível 0: cabine ociosa ou em estado de porta no andar da chamada.
        -- Nível 1: cabine em movimento no sentido da chamada que ainda não passou do andar.
        -- Nível 2: demais cabines disponíveis.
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

      -- A comparação estrita mantém a cabine de menor índice em caso de empate.
      if (v_cost_tmp < v_best_cost) then
        v_best_cost := v_cost_tmp;
        v_best_id   := e;
        v_eligible  := '1';
      end if;

    end loop;

    w_best_elev    <= v_best_id;
    w_has_eligible <= v_eligible;

  end process p_po_cost_eval;

  -- PO: registra as saídas do despacho.
  p_po_outputs : process (clk, reset) is
  begin

    if (reset = '1') then
      r_assign_floor <= (others => 0);
      r_assign_dir   <= (others => DIR_IDLE);
      r_assign_valid <= (others => '0');
    elsif rising_edge(clk) then
      r_assign_valid <= (others => '0'); -- O pulso de atribuição dura um ciclo.
      if ((cmd_commit_assign = '1') and (w_has_eligible = '1')) then
        r_assign_floor(w_best_elev) <= r_cand_floor;
        r_assign_dir(w_best_elev)   <= r_cand_dir;
        r_assign_valid(w_best_elev) <= '1';
      end if;
    end if;

  end process p_po_outputs;

  -- PC: registrador de estado com reset assíncrono.
  p_pc_state_reg : process (clk, reset) is
  begin

    if (reset = '1') then
      r_state <= st_idle;
    elsif rising_edge(clk) then
      r_state <= w_next_state;
    end if;

  end process p_pc_state_reg;

  -- PC: start habilita a saída de st_idle. Um despacho iniciado segue até st_assign.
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
