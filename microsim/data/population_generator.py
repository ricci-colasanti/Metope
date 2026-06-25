"""Generate synthetic test populations."""

import pandas as pd
import numpy as np
from typing import List, Dict


class PopulationGenerator:
    """Generates synthetic test populations for the simulation."""
    
    def __init__(self):
        self.rng = np.random.default_rng(seed=123)
    
    def generate_individuals(self, n_people: int, areas: List[str], 
                              age_distribution: Dict = None) -> pd.DataFrame:
        """Generate a synthetic population."""
        if age_distribution is None:
            age_distribution = {
                (0, 18): 0.20,
                (18, 30): 0.15,
                (30, 50): 0.30,
                (50, 65): 0.20,
                (65, 100): 0.15
            }
        
        ages = self._sample_ages(n_people, age_distribution)
        area_assignments = self.rng.choice(areas, size=n_people)
        sexes = self.rng.choice(['M', 'F'], size=n_people, p=[0.49, 0.51])
        
        df = pd.DataFrame({
            'person_id': range(1, n_people + 1),
            'age': ages,
            'sex': sexes,
            'area': area_assignments,
            'alive': True,
        })
        
        return df
    
    def _sample_ages(self, n: int, age_distribution: Dict) -> np.ndarray:
        """Sample ages from the given distribution."""
        ages = []
        
        for (min_age, max_age), proportion in age_distribution.items():
            n_in_group = int(n * proportion)
            group_ages = self.rng.integers(min_age, max_age + 1, size=n_in_group)
            ages.extend(group_ages)
        
        remaining = n - len(ages)
        if remaining > 0:
            first_min, first_max = list(age_distribution.keys())[0]
            extra_ages = self.rng.integers(first_min, first_max + 1, size=remaining)
            ages.extend(extra_ages)
        
        self.rng.shuffle(ages)
        return np.array(ages)


def create_test_population():
    """Quick function to generate a test population."""
    generator = PopulationGenerator()
    areas = [1, 2, 3]
    population = generator.generate_individuals(n_people=3000, areas=areas)
    
    print("Population generated:")
    print(f"Total: {len(population)} individuals")
    print(f"Areas: {population['area'].unique()}")
    print(f"\nAge distribution:")
    print(population['age'].describe())
    print(f"\nSex distribution:")
    print(population['sex'].value_counts())
    print(f"\nBy area:")
    print(population.groupby('area').size())
    
    return population


if __name__ == "__main__":
    pop = create_test_population()
    pop.to_csv('data/test_population.csv', index=False)
    print("\nTest population saved to 'data/test_population.csv'")
