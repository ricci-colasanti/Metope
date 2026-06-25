"""Age-specific mortality model."""

import pandas as pd
import numpy as np
from core.base_model import DemographicModel


class MortalityModel(DemographicModel):
    """Kills people based on age-specific mortality rates."""
    
    def __init__(self, config):
        super().__init__(config)
        self.required_columns = ['age', 'sex']
        self.generated_columns = ['alive']
        
        self.mortality_rates = config.get('data_registry', {}).get('mortality_rates')
        
        if self.mortality_rates is None:
            self.mortality_rates = {
                0: 5.0, 1: 0.5, 5: 0.2, 10: 0.2, 15: 0.5,
                20: 0.8, 25: 0.9, 30: 1.0, 35: 1.2, 40: 1.6,
                45: 2.0, 50: 3.0, 55: 4.5, 60: 7.0, 65: 12.0,
                70: 20.0, 75: 35.0, 80: 60.0, 85: 100.0,
            }
        
        self.rng = np.random.default_rng(seed=42)
    
    def _get_mortality_rate(self, age: int) -> float:
        """Get mortality rate for a given age (per 1000)."""
        if age < 1:
            return self.mortality_rates[0]
        elif age >= 85:
            return self.mortality_rates[85]
        else:
            for bracket in sorted(self.mortality_rates.keys()):
                if age < bracket:
                    return self.mortality_rates[bracket]
            return self.mortality_rates[85]
    
    def transition(self, population: pd.DataFrame, year: int) -> pd.DataFrame:
        if 'alive' not in population.columns:
            population['alive'] = True
        
        mortality_probs = population['age'].apply(
            lambda age: self._get_mortality_rate(age) / 1000.0
        )
        
        random_draws = self.rng.random(len(population))
        dies = random_draws < mortality_probs
        
        population.loc[dies, 'alive'] = False
        
        return population
    
    def get_parameters(self) -> dict:
        return {
            'type': 'age_specific_mortality',
            'rates': self.mortality_rates
        }
