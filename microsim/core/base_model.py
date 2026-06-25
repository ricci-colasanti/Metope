"""Base model interface for all demographic models."""

from abc import ABC, abstractmethod
import pandas as pd


class DemographicModel(ABC):
    """Base interface that all models must implement."""
    
    def __init__(self, config: dict):
        self.config = config
        self.name = self.__class__.__name__
        self.required_columns = []
        self.generated_columns = []
    
    @abstractmethod
    def transition(self, population: pd.DataFrame, year: int) -> pd.DataFrame:
        """Apply the model to the population for one year."""
        pass
    
    @abstractmethod
    def get_parameters(self) -> dict:
        """Return model parameters for logging."""
        pass
