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
        invalid_floor_err : out std_logic
    );
end entity elevator_datapath;

architecture stub of elevator_datapath is
begin
    -- TODO [Integrante 1]: Implementar registradores e comparadores da PO
    current_floor     <= 0;
    current_dir       <= DIR_IDLE;
    has_req_here      <= '0';
    has_req_above     <= '0';
    has_req_below     <= '0';
    door_timer_done   <= '0';
    invalid_floor_err <= '0';
end architecture stub;
