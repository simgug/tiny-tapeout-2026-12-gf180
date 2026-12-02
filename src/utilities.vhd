library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;
    use IEEE.NUMERIC_STD.ALL;
    use IEEE.MATH_REAL.ALL;

package utilities is

    function clog2 (x : INTEGER) return INTEGER;

    function resize (x : STD_LOGIC_VECTOR; new_size : INTEGER) return STD_LOGIC_VECTOR;

    function slice (x : STD_LOGIC_VECTOR; lo : INTEGER; hi : INTEGER) return STD_LOGIC_VECTOR;

    function bin_to_gray (x : STD_LOGIC_VECTOR) return STD_LOGIC_VECTOR;

    function gray_to_bin (x : STD_LOGIC_VECTOR) return STD_LOGIC_VECTOR;

end package utilities;

package body utilities is

    function clog2 (x : INTEGER) return INTEGER is
    begin
        if (x <= 0) then
            return 0;
        else
            return integer(ceil(log2(real(x))));
        end if;
    end function clog2;

    function resize (x : STD_LOGIC_VECTOR; new_size : INTEGER) return STD_LOGIC_VECTOR is
        variable temp   : STD_LOGIC_VECTOR(new_size - 1 downto 0);
    begin
        if (x'length < new_size) then
            temp                        := (others => '0');
            temp(x'length - 1 downto 0) := x;
        else
            temp    := x(new_size - 1 downto 0);
        end if;
        return temp;
    end function resize;

    function slice (x : STD_LOGIC_VECTOR; lo : INTEGER; hi : INTEGER) return STD_LOGIC_VECTOR is
        variable temp   : STD_LOGIC_VECTOR(hi - lo downto 0);
    begin
        temp    := x(hi downto lo);
        return temp;
    end function slice;

    function bin_to_gray (x : STD_LOGIC_VECTOR) return STD_LOGIC_VECTOR is
        variable temp   : STD_LOGIC_VECTOR(x'range);
    begin
        temp(x'high)    := x(x'high);
        for i in x'high - 1 downto 0 loop
            temp(i) := x(i) xor x(i + 1);
        end loop;
        return temp;
    end function bin_to_gray;

    function gray_to_bin (x : STD_LOGIC_VECTOR) return STD_LOGIC_VECTOR is
        variable temp   : STD_LOGIC_VECTOR(x'range);
    begin
        temp(x'high)    := x(x'high);
        for i in x'high - 1 downto 0 loop
            temp(i) := x(i) xor temp(i + 1);
        end loop;
        return temp;
    end function gray_to_bin;

end package body utilities;
