"""Exercise the cross-version runner without GTAP data or build artifacts."""
import subprocess
import tempfile
import unittest
from pathlib import Path

from compare_builds import CHILD, busy, identity


class Controls(unittest.TestCase):
    def test_idle_sampling(self):
        self.assertAlmostEqual(busy(({2: (10, 4)},), ({2: (110, 97)},), 2), 0.07)

    def test_detect_changed_library(self):
        with tempfile.TemporaryDirectory() as tmp:
            lib = Path(tmp)
            for name in ("DESCRIPTION", "R/GEModelR.rdb", "R/GEModelR.rdx", "libs/GEModelR.so"):
                f = lib / "GEModelR" / name
                f.parent.mkdir(parents=True, exist_ok=True)
                f.write_text(name)
            old = identity(lib)
            f.write_text("changed")
            self.assertNotEqual(old, identity(lib))

    def test_pair_controls(self):
        with tempfile.TemporaryDirectory() as tmp:
            subprocess.run(["Rscript", "--vanilla", "-e", """
              a = list(inputs = "a", index = "i", solution = c(x = 1), fields = list(q = 42))
              saveRDS(a,"ref")
              saveRDS(a,"exact")
              for(k in names(a)){
                b = a
                b[[k]] = switch(k, inputs="b", index="j", solution=c(x=1.1), fields=list(q=41))
                saveRDS(b,k)
              }
              names(a$solution) = "y"
              saveRDS(a,"relabel")
            """], cwd=tmp, check=True)
            for test in ("exact", "inputs", "index", "solution", "fields", "relabel"):
                result = subprocess.run(["Rscript", "--vanilla", CHILD.resolve(), "compare", "ref", test],
                                        cwd=tmp, capture_output=True)
                self.assertEqual(result.returncode == 0, test == "exact", test)


if __name__ == "__main__":
    unittest.main()
