from types import SimpleNamespace

from Scripts.treino.treinar import EntCoefDecay

failures = []


class _FakeLogger:
    def record(self, _key, _value):
        pass


def check(label: str, got: float, expected: float) -> None:
    if abs(got - expected) > 1e-9:
        failures.append(f"  {label}: esperado {expected!r}, veio {got!r}")
    else:
        print(f"  OK  {label} = {got:.6f}")


def ent_at(start_steps: int, steps_now: int) -> tuple:
    model = SimpleNamespace(num_timesteps=start_steps, ent_coef=None, logger=_FakeLogger())
    decay = EntCoefDecay(0.05, 0.001, 200_000)
    decay.model = model
    decay._on_training_start()
    at_start = model.ent_coef
    model.num_timesteps = steps_now
    decay._on_rollout_start()
    return at_start, model.ent_coef


def main() -> int:
    print("\n[CONTROLE] treino do zero")
    start, mid = ent_at(0, 100_000)
    check("passo 0", start, 0.05)
    check("passo 100k (metade do decaimento)", mid, 0.05 + 0.5 * (0.001 - 0.05))
    check("passo 250k (decaimento completo)", ent_at(0, 250_000)[1], 0.001)
    print("\n[CASO] retomada de um modelo com 300k passos")
    start, later = ent_at(300_000, 320_000)
    check("comeco do bloco retomado (antes: 0,05)", start, 0.001)
    check("20k passos depois", later, 0.001)
    if failures:
        print(f"\nFALHOU ({len(failures)}):")
        print("\n".join(failures))
        return 1
    print("\nTODOS OS TESTES PASSARAM")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
