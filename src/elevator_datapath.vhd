library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.elevator_pkg.all;

-- [Integrante 1] Parte Operativa (PO) do elevador individual
entity elevator_datapath is
    port (
        clk               : in  std_logic;
        reset             : in  std_logic;

        -- Entradas de pedidos (internos e atribuidos pelo escalonador)
        local_req_floor   : in  floor_raw_t;
        local_req_valid   : in  std_logic;
        ext_assign_floor  : in  floor_valid_t;
        ext_assign_dir    : in  direction_t;
        ext_assign_valid  : in  std_logic;

        -- Sinais de controle vindos da PC (elevator_control_unit)
        cmd_inc_floor     : in  std_logic;
        cmd_dec_floor     : in  std_logic;
        cmd_set_dir       : in  direction_t;
        cmd_load_dir      : in  std_logic;
        cmd_clear_floor   : in  std_logic;
        cmd_door_cnt_rst  : in  std_logic;
        cmd_door_cnt_en   : in  std_logic;

        -- Sinais de status para a PC e para o escalonador global
        current_floor     : out floor_valid_t;
        current_dir       : out direction_t;
        has_req_here      : out std_logic;
        has_req_above     : out std_logic;
        has_req_below     : out std_logic;
        door_timer_done   : out std_logic;
        invalid_floor_err : out std_logic;

        -- Na borda de entrada em manutenção, descarta só atribuições externas.
        out_of_service    : in  std_logic := '0'
    );
end entity elevator_datapath;

architecture rtl of elevator_datapath is
    signal r_floor        : floor_valid_t;
    signal r_dir          : direction_t;
    signal r_local_req    : request_vector_t;
    signal r_ext_up_req   : request_vector_t;
    signal r_ext_down_req : request_vector_t;
    signal r_door_count   : natural range 0 to DOOR_OPEN_TIME;
    signal r_invalid_err  : std_logic;
    signal s_requests     : request_vector_t;
    signal s_req_above    : request_vector_t;
    signal s_req_below    : request_vector_t;
begin
    p_registers : process (clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                r_floor        <= MIN_FLOOR;
                r_dir          <= DIR_IDLE;
                r_local_req    <= (others => '0');
                r_ext_up_req   <= (others => '0');
                r_ext_down_req <= (others => '0');
                r_door_count   <= 0;
                r_invalid_err  <= '0';
            else
                -- Comandos simultâneos de subida e descida mantêm o andar.
                if cmd_inc_floor = '1' and cmd_dec_floor = '0' and r_floor < MAX_FLOOR then
                    r_floor <= r_floor + 1;
                elsif cmd_dec_floor = '1' and cmd_inc_floor = '0' and r_floor > MIN_FLOOR then
                    r_floor <= r_floor - 1;
                end if;

                if cmd_load_dir = '1' then
                    r_dir <= cmd_set_dir;
                end if;

                if cmd_clear_floor = '1' and out_of_service = '0' then
                    r_local_req(r_floor) <= '0';
                end if;

                -- As inclusões vêm depois da limpeza para preservar pedidos novos
                -- que cheguem ao mesmo andar na mesma borda.
                r_invalid_err <= '0';
                if local_req_valid = '1' then
                    if is_valid_floor(local_req_floor) then
                        r_local_req(local_req_floor) <= '1';
                    else
                        r_invalid_err <= '1';
                    end if;
                end if;

                -- A manutenção prevalece sobre a limpeza por andar e sobre
                -- atribuições em trânsito. Os pedidos locais ficam preservados.
                if out_of_service = '1' then
                    r_ext_up_req   <= (others => '0');
                    r_ext_down_req <= (others => '0');
                else
                    if cmd_clear_floor = '1' then
                        r_ext_up_req(r_floor)   <= '0';
                        r_ext_down_req(r_floor) <= '0';
                    end if;
                    if ext_assign_valid = '1' then
                        if ext_assign_dir = DIR_UP and ext_assign_floor < MAX_FLOOR then
                            r_ext_up_req(ext_assign_floor) <= '1';
                        elsif ext_assign_dir = DIR_DOWN and ext_assign_floor > MIN_FLOOR then
                            r_ext_down_req(ext_assign_floor) <= '1';
                        end if;
                    end if;
                end if;

                -- O reset do contador tem prioridade sobre a contagem.
                if cmd_door_cnt_rst = '1' then
                    r_door_count <= 0;
                elsif cmd_door_cnt_en = '1' and r_door_count < DOOR_OPEN_TIME then
                    r_door_count <= r_door_count + 1;
                end if;
            end if;
        end if;
    end process p_registers;

    -- Cada comparação usa um índice fixo dentro dos limites do prédio.
    s_requests <= r_local_req or r_ext_up_req or r_ext_down_req;

    gen_compare_requests : for floor in MIN_FLOOR to MAX_FLOOR generate
        s_req_above(floor) <= s_requests(floor) when floor > r_floor else '0';
        s_req_below(floor) <= s_requests(floor) when floor < r_floor else '0';
    end generate gen_compare_requests;

    current_floor     <= r_floor;
    current_dir       <= r_dir;
    has_req_here      <= s_requests(r_floor);
    has_req_above     <= or s_req_above;
    has_req_below     <= or s_req_below;
    door_timer_done   <= '1' when r_door_count = DOOR_OPEN_TIME else '0';
    invalid_floor_err <= r_invalid_err;
end architecture rtl;
