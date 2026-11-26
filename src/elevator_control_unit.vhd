library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.elevator_pkg.all;

-- [Integrante 2] Parte de Controle (PC) do elevador individual
-- Regra: PC apenas le status e emite comandos (nao manipula dados diretamente)
entity elevator_control_unit is
    port (
        clk              : in  std_logic;
        reset            : in  std_logic;
        start            : in  std_logic;
        out_of_service   : in  std_logic;

        -- Status vindos da PO (elevator_datapath)
        current_floor    : in  floor_valid_t;
        current_dir      : in  direction_t;
        has_req_here     : in  std_logic;
        has_req_above    : in  std_logic;
        has_req_below    : in  std_logic;
        door_timer_done  : in  std_logic;

        -- Comandos para a PO
        cmd_inc_floor    : out std_logic;
        cmd_dec_floor    : out std_logic;
        cmd_set_dir      : out direction_t;
        cmd_load_dir     : out std_logic;
        cmd_clear_floor  : out std_logic;
        cmd_door_cnt_rst : out std_logic;
        cmd_door_cnt_en  : out std_logic;

        -- Status externo para o escalonador e top-level
        fsm_state        : out elevator_state_t;
        service_done     : out std_logic;
        serviced_floor   : out floor_valid_t;
        serviced_dir     : out direction_t
    );
end entity elevator_control_unit;

architecture stub of elevator_control_unit is
begin
    -- TODO [Integrante 2]: Implementar FSM do elevador
    cmd_inc_floor    <= '0';
    cmd_dec_floor    <= '0';
    cmd_set_dir      <= DIR_IDLE;
    cmd_load_dir     <= '0';
    cmd_clear_floor  <= '0';
    cmd_door_cnt_rst <= '1';
    cmd_door_cnt_en  <= '0';
    fsm_state        <= ST_IDLE;
    service_done     <= '0';
    serviced_floor   <= 0;
    serviced_dir     <= DIR_IDLE;
end architecture stub;
