#!/usr/bin/env python
"""
Simple microsimulation runner with data validation.
"""

import pandas as pd
from pathlib import Path
import logging
import sys

from core.engine import MicrosimulationEngine
from core.data_registry import DataRegistry
from core.loader import ModelLoader
from core.data_checker import check_population_data
from data.population_generator import create_test_population

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)


def main(skip_validation: bool = False):
    """Run the simulation with data validation."""
    
    Path('data').mkdir(exist_ok=True)
    Path('outputs').mkdir(exist_ok=True)
    
    # 1. Create or load population
    population_path = Path('data/test_population.csv')
    if population_path.exists():
        logger.info(f"Loading population from {population_path}")
        population = pd.read_csv(population_path)
    else:
        logger.info("Generating test population...")
        population = create_test_population()
        population.to_csv(population_path, index=False)
    
    logger.info(f"Population loaded: {len(population):,} individuals across {len(population['area'].unique())} areas")
    
    # 2. Validate data against model requirements (unless skipped)
    if not skip_validation:
        logger.info("\n" + "="*60)
        logger.info("RUNNING DATA VALIDATION")
        logger.info("="*60)
        
        is_valid = check_population_data(str(population_path))
        
        if not is_valid:
            logger.error("Data validation failed. Fix issues or run with --skip-validation")
            sys.exit(1)
        logger.info("Data validation passed!\n")
    
    # 3. Setup data registry
    data_registry = DataRegistry()
    data_registry.register('mortality_rates', {
        0: 4.0, 1: 0.4, 5: 0.2, 10: 0.2, 15: 0.5,
        20: 0.8, 25: 0.9, 30: 1.0, 35: 1.2, 40: 1.6,
        45: 2.0, 50: 3.0, 55: 4.5, 60: 7.0, 65: 12.0,
        70: 20.0, 75: 35.0, 80: 60.0, 85: 100.0
    })
    
    # 4. Load models
    loader = ModelLoader('config/models.yaml')
    models = loader.load_models(data_registry)
    logger.info(f"Loaded {len(models)} models")
    
    # 5. Create engine and run
    engine = MicrosimulationEngine(
        initial_population=population,
        models=models,
        data_registry=data_registry
    )
    
    # Run for 10 years
    final_population = engine.run(end_year=2035)
    
    # 6. Final summary
    logger.info("\n=== Simulation Complete ===")
    logger.info(f"Final population: {len(final_population):,}")
    
    if 'alive' in final_population.columns:
        alive = final_population[final_population['alive']].shape[0]
        dead = len(final_population) - alive
        logger.info(f"Alive: {alive:,}")
        logger.info(f"Died during simulation: {dead:,}")
        
        logger.info("\nBy area:")
        area_summary = final_population.groupby('area').apply(
            lambda x: f"Total: {len(x):,}, Alive: {x['alive'].sum():,}"
        )
        for area, summary in area_summary.items():
            logger.info(f"Area {area}: {summary}")
    
    # Save final population
    final_population.to_csv('outputs/final_population.csv', index=False)
    logger.info("Final population saved to 'outputs/final_population.csv'")


if __name__ == "__main__":
    import argparse
    
    parser = argparse.ArgumentParser(description='Run demographic microsimulation')
    parser.add_argument('--skip-validation', action='store_true',
                       help='Skip data validation (faster but less safe)')
    parser.add_argument('--check-only', action='store_true',
                       help='Only run data validation, not the simulation')
    parser.add_argument('--population', type=str, default='data/test_population.csv',
                       help='Path to population CSV file')
    
    args = parser.parse_args()
    
    if args.check_only:
        # Just run the data checker
        check_population_data(args.population)
    else:
        main(skip_validation=args.skip_validation)
