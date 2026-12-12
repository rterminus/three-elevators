library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.elevator_pkg.all;


entity elevator_control_unit is
    port (
        clk              : in  std_logic;
        reset            : in  std_logic;
        start            : in  std_logic;
        out_of_service   : in  std_logic;

        -- Sinais de condição da PO.
        current_floor    : in  floor_valid_t;
        current_dir      : in  direction_t;
        has_req_here     : in  std_logic;
        has_req_above    : in  std_logic;
        has_req_below    : in  std_logic;
        door_timer_done  : in  std_logic;

        -- Comandos para a PO.
        cmd_inc_floor    : out std_logic;
        cmd_dec_floor    : out std_logic;
        cmd_set_dir      : out direction_t;
        cmd_load_dir     : out std_logic;
        cmd_clear_floor  : out std_logic;
        cmd_door_cnt_rst : out std_logic;
        cmd_door_cnt_en  : out std_logic;

        -- Estado da cabine e confirmação de atendimento.
        fsm_state        : out elevator_state_t;
        service_done     : out std_logic;
        serviced_floor   : out floor_valid_t;
        serviced_dir     : out direction_t
    );
end entity elevator_control_unit;


architecture rtl of elevator_control_unit is
    signal s_state      : elevator_state_t;
    signal s_next_state : elevator_state_t;
    signal s_op_en      : std_logic;
begin
    -- Inibe comandos e confirmações durante reset, manutenção ou desabilitação por start.
    s_op_en <= '1' when (reset = '0' and out_of_service = '0' and start = '1') else '0';

    -- Registrador de estado com reset síncrono.
    p_state_reg : process (clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                s_state <= ST_IDLE;
            else
                s_state <= s_next_state;
            end if;
        end if;
    end process p_state_reg;

    -- Prioridade da FSM: reset, manutenção, desabilitação por start e operação normal.
    p_next_state : process (s_state, reset, out_of_service, start, current_dir,
                            has_req_here, has_req_above, has_req_below,
                            door_timer_done)
    begin
        s_next_state <= s_state;

        if reset = '1' then
            s_next_state <= ST_IDLE;
        elsif out_of_service = '1' then
            s_next_state <= ST_OUT_OF_SERVICE;
        elsif start = '0' then
            s_next_state <= ST_IDLE;
        else
            case s_state is
                when ST_IDLE =>
                    -- Em repouso, atende primeiro o andar atual e depois pedidos acima.
                    if has_req_here = '1' then
                        s_next_state <= ST_DOOR_OPENING;
                    elsif has_req_above = '1' then
                        s_next_state <= ST_MOVING_UP;
                    elsif has_req_below = '1' then
                        s_next_state <= ST_MOVING_DOWN;
                    else
                        s_next_state <= ST_IDLE;
                    end if;

                when ST_MOVING_UP =>
                    if has_req_here = '1' then
                        s_next_state <= ST_DOOR_OPENING;
                    elsif has_req_above = '1' then
                        s_next_state <= ST_MOVING_UP;
                    elsif has_req_below = '1' then
                        s_next_state <= ST_MOVING_DOWN;
                    else
                        s_next_state <= ST_IDLE;
                    end if;

                when ST_MOVING_DOWN =>
                    if has_req_here = '1' then
                        s_next_state <= ST_DOOR_OPENING;
                    elsif has_req_below = '1' then
                        s_next_state <= ST_MOVING_DOWN;
                    elsif has_req_above = '1' then
                        s_next_state <= ST_MOVING_UP;
                    else
                        s_next_state <= ST_IDLE;
                    end if;

                when ST_DOOR_OPENING =>
                    s_next_state <= ST_DOOR_OPEN;

                when ST_DOOR_OPEN =>
                    if door_timer_done = '1' then
                        s_next_state <= ST_DOOR_CLOSING;
                    else
                        s_next_state <= ST_DOOR_OPEN;
                    end if;

                when ST_DOOR_CLOSING =>
                    -- Reabre se houver pedido no andar. Ao sair, mantém o sentido se houver pedido adiante.
                    if has_req_here = '1' then
                        s_next_state <= ST_DOOR_OPENING;
                    elsif current_dir = DIR_DOWN and has_req_below = '1' then
                        s_next_state <= ST_MOVING_DOWN;
                    elsif current_dir /= DIR_DOWN and has_req_above = '1' then
                        s_next_state <= ST_MOVING_UP;
                    elsif has_req_above = '1' then
                        s_next_state <= ST_MOVING_UP;
                    elsif has_req_below = '1' then
                        s_next_state <= ST_MOVING_DOWN;
                    else
                        s_next_state <= ST_IDLE;
                    end if;

                when ST_OUT_OF_SERVICE =>
                    s_next_state <= ST_IDLE;

                when others =>
                    s_next_state <= ST_IDLE;
            end case;
        end if;
    end process p_next_state;

    -- Decodificação dos comandos da PO.
    p_outputs : process (s_state, s_op_en, current_dir, has_req_here,
                         has_req_above, has_req_below, door_timer_done)
    begin
        cmd_inc_floor    <= '0';
        cmd_dec_floor    <= '0';
        cmd_set_dir      <= DIR_IDLE;
        cmd_load_dir     <= '0';
        cmd_clear_floor  <= '0';
        cmd_door_cnt_rst <= '0';
        cmd_door_cnt_en  <= '0';
        service_done     <= '0';

        if s_op_en = '1' then
            case s_state is
                when ST_IDLE =>
                    cmd_load_dir <= '1';
                    if has_req_here = '1' then
                        cmd_set_dir <= DIR_IDLE;
                    elsif has_req_above = '1' then
                        cmd_set_dir <= DIR_UP;
                    elsif has_req_below = '1' then
                        cmd_set_dir <= DIR_DOWN;
                    else
                        cmd_set_dir <= DIR_IDLE;
                    end if;

                when ST_MOVING_UP =>
                    -- Ao detectar um pedido no andar atual, prepara a parada sem avançar mais um andar.
                    if has_req_here = '0' then
                        cmd_load_dir <= '1';
                        if has_req_above = '1' then
                            cmd_inc_floor <= '1';
                            cmd_set_dir   <= DIR_UP;
                        elsif has_req_below = '1' then
                            cmd_set_dir   <= DIR_DOWN;
                        else
                            cmd_set_dir   <= DIR_IDLE;
                        end if;
                    end if;

                when ST_MOVING_DOWN =>
                    if has_req_here = '0' then
                        cmd_load_dir <= '1';
                        if has_req_below = '1' then
                            cmd_dec_floor <= '1';
                            cmd_set_dir   <= DIR_DOWN;
                        elsif has_req_above = '1' then
                            cmd_set_dir   <= DIR_UP;
                        else
                            cmd_set_dir   <= DIR_IDLE;
                        end if;
                    end if;

                when ST_DOOR_OPENING =>
                    cmd_clear_floor  <= '1';
                    cmd_door_cnt_rst <= '1';
                    service_done     <= '1';

                when ST_DOOR_OPEN =>
                    if door_timer_done = '0' then
                        cmd_door_cnt_en <= '1';
                    end if;

                when ST_DOOR_CLOSING =>
                    if has_req_here = '0' then
                        cmd_load_dir <= '1';
                        if current_dir = DIR_DOWN then
                            if has_req_below = '1' then
                                cmd_set_dir <= DIR_DOWN;
                            elsif has_req_above = '1' then
                                cmd_set_dir <= DIR_UP;
                            else
                                cmd_set_dir <= DIR_IDLE;
                            end if;
                        else
                            if has_req_above = '1' then
                                cmd_set_dir <= DIR_UP;
                            elsif has_req_below = '1' then
                                cmd_set_dir <= DIR_DOWN;
                            else
                                cmd_set_dir <= DIR_IDLE;
                            end if;
                        end if;
                    end if;

                when ST_OUT_OF_SERVICE =>
                    null;

                when others =>
                    null;
            end case;
        end if;
    end process p_outputs;

    fsm_state      <= s_state;
    -- serviced_floor e serviced_dir são válidos quando service_done está ativo.
    serviced_floor <= current_floor;
    serviced_dir   <= current_dir;
end architecture rtl;
