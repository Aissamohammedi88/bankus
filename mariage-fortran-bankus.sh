cd ~/bankus_projet/bankus && cat > bk2f.py <<'FIN'
import sys, subprocess
from decimal import Decimal, ROUND_HALF_UP, getcontext
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent / "lib"))
from bankus_core import parse_source
getcontext().prec = 60
MAX = 10**26 - 1

def stop(msg):
    raise SystemExit("bk2f : " + msg)

def cents(e, arrondir):
    if e[0] != "money":
        stop("seuls les montants écrits en clair sont gérés")
    d = Decimal(e[1]) * 100
    c = d.quantize(Decimal(1), rounding=ROUND_HALF_UP)
    if not arrondir and c != d:
        stop("plus de 2 décimales")
    if not 0 <= c <= MAX:
        stop("montant négatif ou hors capacité")
    return f"{int(c)}_16", e[2]

def texte(t):
    return "'" + t.replace("'", "''") + "'"

src = Path(sys.argv[1]).resolve()
var, devises, corps = {}, set(), []
for s in parse_source(src.read_text(encoding="utf-8"), src.name):
    if s[0] == "decl" and s[1] == "money":
        v, d = cents(s[3], False)
        devises.add(d)
        var[s[2]] = f"v{len(var)}"
        corps.append(f"{var[s[2]]} = {v}")
    elif s[0] == "transfer":
        m, d = cents(s[1], True)
        devises.add(d)
        a, b = var[s[2]], var[s[3]]
        corps += [f"if ({m} <= 0 .or. {m} > {a}) call refus('solde insuffisant ou montant nul')",
                  f"if ({b} > {MAX}_16 - {m}) call refus('depassement de capacite')",
                  f"{a} = {a} - {m}", f"{b} = {b} + {m}"]
    elif s[0] == "print":
        morceaux = []
        for p in s[1]:
            if p[0] == "lit":
                morceaux.append(texte(p[1]))
            elif p[1][0] == "var" and p[1][1] in var and p[2] in ("money", None):
                morceaux.append(f"euros({var[p[1][1]]})")
            else:
                stop("print non géré")
        corps.append("write(*,'(a)') " + " // ".join(morceaux or ["''"]))
    else:
        stop(f"instruction « {s[0]} » non gérée")
if len(devises - {None}) > 1:
    stop("plusieurs devises")

code = ["program bankus", "implicit none"]
code += [f"integer(16) :: {v}" for v in var.values()]
code += corps + ["contains",
  "function euros(c) result(r)", "integer(16), intent(in) :: c", "character(:), allocatable :: r",
  "character(60) :: t", "write(t,'(i0,a,i2.2)') c/100_16, ',', int(mod(c,100_16))", "r = trim(t)",
  "end function", "subroutine refus(m)", "character(*), intent(in) :: m",
  "write(*,'(a)') 'REFUS : ' // m", "stop 1", "end subroutine", "end program"]
f90, exe = src.with_suffix(".f90"), src.with_suffix(".fbin")
f90.write_text("\n".join(code) + "\n", encoding="utf-8")
subprocess.run(["gfortran", "-ffree-line-length-none", str(f90), "-o", str(exe)], check=True)
sys.exit(subprocess.run([str(exe)]).returncode)
FIN
sed -e 's/def traduit(bk):/def traduit(bk):\n    return run([sys.executable, "bk2f.py", str(bk)])/' \
    -e 's/BANKUS->COBOL/BANKUS->FORTRAN/' vs2.py > vs3.py && python3 vs3.py
