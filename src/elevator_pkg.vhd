library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package elevator_pkg is
    -- Configuração do prédio e codificação dos andares. Os códigos 33 a 63 são inválidos.
    constant NUM_FLOORS     : natural := 33;
    constant MIN_FLOOR      : natural := 0;
    constant MAX_FLOOR      : natural := 32;
    constant NUM_ELEVATORS  : natural := 3;
    constant FLOOR_WIDTH    : natural := 6;
    constant ELEV_ID_WIDTH  : natural := 2; -- Identificadores de 0 a 2. O código 3 não identifica uma cabine.
    constant DOOR_OPEN_TIME : natural := 3; -- bordas com contagem habilitada

    -- Andares e identificadores com faixas explícitas.
    subtype floor_raw_t   is integer range 0 to 63;
    subtype floor_valid_t is integer range 0 to 32;
    subtype elev_id_t     is integer range 0 to 3;

    -- Vetor de chamadas por andar (bit i = andar i)
    subtype request_vector_t is std_logic_vector(MAX_FLOOR downto MIN_FLOOR);

    -- Sentido de deslocamento da cabine.
    type direction_t is (
        DIR_IDLE,
        DIR_UP,
        DIR_DOWN
    );

    -- Estados da FSM de cada elevador individual
    type elevator_state_t is (
        ST_IDLE,
        ST_MOVING_UP,
        ST_MOVING_DOWN,
        ST_DOOR_OPENING,
        ST_DOOR_OPEN,
        ST_DOOR_CLOSING,
        ST_OUT_OF_SERVICE
    );

    -- Vetores de acompanhamento indexados por cabine.
    type floor_array_t is array (0 to NUM_ELEVATORS - 1) of floor_valid_t;
    type dir_array_t   is array (0 to NUM_ELEVATORS - 1) of direction_t;
    type state_array_t is array (0 to NUM_ELEVATORS - 1) of elevator_state_t;

    function is_valid_floor(f : floor_raw_t) return boolean;

end package elevator_pkg;

package body elevator_pkg is
    function is_valid_floor(f : floor_raw_t) return boolean is
    begin
        return (f >= MIN_FLOOR) and (f <= MAX_FLOOR);
    end function is_valid_floor;
end package body elevator_pkg;
