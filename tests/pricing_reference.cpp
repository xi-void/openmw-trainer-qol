// Independent scalar reference for the equations cited in TRAINING_BACKEND.md.
// This checks arithmetic against C++ float, not the running OpenMW engine.
#include <algorithm>
#include <array>
#include <cmath>
#include <iostream>

using Actor = std::array<float, 6>; // mercantile, luck, personality, fatigue base/mod/current

float score(const Actor& actor, float offset, float fatigueBase, float fatigueMult)
{
    const float maximum = std::max(0.0f, actor[3] + actor[4]);
    const float ratio = std::floor(maximum) == 0 ? 1.0f : std::max(0.0f, actor[5] / maximum);
    const float fatigue = fatigueBase - fatigueMult * (1.0f - ratio);
    float value = offset + std::min(100.0f, actor[0]);
    value += std::min(10.0f, 0.1f * actor[1]);
    value += std::min(10.0f, 0.2f * actor[2]);
    return value * fatigue;
}

int main()
{
    float level, fatigueBase, fatigueMult;
    int mod, disposition;
    Actor player{}, trainer{};
    while (std::cin >> level >> mod >> disposition >> fatigueBase >> fatigueMult)
    {
        for (float& value : player) std::cin >> value;
        for (float& value : trainer) std::cin >> value;
        if (!std::cin) return 1;
        const int base = static_cast<int>(level * mod);
        if (base == 0) { std::cout << 0 << '\n'; continue; }
        const float difference = score(player, disposition - 50, fatigueBase, fatigueMult)
            - score(trainer, 0, fatigueBase, fatigueMult);
        const float factor = 0.01f * (100.0f - 0.5f * difference);
        std::cout << std::max(1, static_cast<int>(base * factor)) << '\n';
    }
}
