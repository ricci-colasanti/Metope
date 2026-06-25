"""Parallel microsimulation engine."""

import pandas as pd
from multiprocessing import Pool, cpu_count
from functools import partial
import logging
from typing import List
from pathlib import Path

logger = logging.getLogger(__name__)


class MicrosimulationEngine:
    """Parallel microsimulation engine that runs models on area chunks."""
    
    def __init__(self, initial_population: pd.DataFrame, models: List, 
                 data_registry=None):
        self.population = initial_population.copy()
        self.models = models
        self.data_registry = data_registry
        self.current_year = 2025
        self.end_year = 2035
        self.num_processes = cpu_count()
        
        # Ensure area column exists for parallelization
        if 'area' not in self.population.columns:
            self.population['area'] = 0
        
    def _process_area(self, area_df: pd.DataFrame, year: int, models: List) -> pd.DataFrame:
        """Process a single area's data through all models (runs in separate process)."""
        area_data = area_df.copy()
        
        for model in models:
            area_data = model.transition(area_data, year)
        
        return area_data
    
    def run_year(self, year: int) -> pd.DataFrame:
        """Run one year of simulation in parallel across areas."""
        area_groups = [group for _, group in self.population.groupby('area')]
        
        if len(area_groups) == 0:
            raise ValueError("No data to process!")
        
        if len(area_groups) == 1:
            logger.info(f"Single area - running sequentially")
            processed = [self._process_area(area_groups[0], year, self.models)]
        else:
            logger.info(f"Processing {len(area_groups)} areas using {self.num_processes} cores")
            process_func = partial(self._process_area, year=year, models=self.models)
            
            with Pool(processes=self.num_processes) as pool:
                processed = pool.map(process_func, area_groups)
        
        return pd.concat(processed, ignore_index=True)
    
    def run(self, end_year: int = None) -> pd.DataFrame:
        """Run the full simulation."""
        if end_year:
            self.end_year = end_year
        
        logger.info(f"Starting simulation from {self.current_year} to {self.end_year}")
        
        for year in range(self.current_year, self.end_year + 1):
            logger.info(f"Simulating year {year}")
            self.population = self.run_year(year)
            
            alive = self.population[self.population['alive']].shape[0] if 'alive' in self.population.columns else len(self.population)
            logger.info(f"Year {year} complete: {alive} alive")
            
            if year % 2 == 0:
                self._save_checkpoint(year)
        
        logger.info("Simulation complete!")
        return self.population
    
    def _save_checkpoint(self, year: int):
        """Save a checkpoint of the population."""
        Path('outputs').mkdir(exist_ok=True)
        filename = f"outputs/population_{year}.csv"
        self.population.to_csv(filename, index=False)
        logger.info(f"Checkpoint saved: {filename}")
