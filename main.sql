USE equipment_rental;
DELIMITER $$

CREATE PROCEDURE sp_overdue_rental_report()
BEGIN
 DECLARE v_done BOOLEAN DEFAULT FALSE;
 DECLARE v_line_id INT UNSIGNED;
 DECLARE v_agreement_id INT UNSIGNED;
 DECLARE v_customer_name VARCHAR(120);
 DECLARE v_equipment_id INT UNSIGNED;
 DECLARE v_equipment_name VARCHAR(120);
 DECLARE v_due_date DATE;
 DECLARE v_days_overdue INT;
 DECLARE cur_overdue CURSOR FOR
 SELECT rl.RentalLineID, rl.AgreementID, c.Name,
        e.EquipmentID, e.EquipmentName, rl.ExpectedReturnDate,
        DATEDIFF(CURDATE(), rl.ExpectedReturnDate)
 FROM RentalLine rl
 JOIN RentalAgreement ra ON ra.AgreementID = rl.AgreementID
 JOIN Customer c ON c.CustomerID = ra.CustomerID
 JOIN Equipment e ON e.EquipmentID = rl.EquipmentID
 WHERE rl.LineStatus IN ('Issued', 'Overdue')
   AND rl.ActualReturnDate IS NULL
   AND rl.ExpectedReturnDate < CURDATE()
 ORDER BY rl.ExpectedReturnDate;
 DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;
 DECLARE EXIT HANDLER FOR SQLEXCEPTION
 BEGIN
   DROP TEMPORARY TABLE IF EXISTS tmp_overdue_report;
   RESIGNAL;
 END;

 CREATE TEMPORARY TABLE IF NOT EXISTS tmp_overdue_report (
   RentalLineID INT UNSIGNED,
   AgreementID INT UNSIGNED,
   CustomerName VARCHAR(120),
   EquipmentID INT UNSIGNED,
   EquipmentName VARCHAR(120),
   ExpectedReturnDate DATE,
   DaysOverdue INT
 );
 TRUNCATE TABLE tmp_overdue_report;

 OPEN cur_overdue;
 read_loop: LOOP
   FETCH cur_overdue INTO v_line_id, v_agreement_id, v_customer_name,
         v_equipment_id, v_equipment_name, v_due_date, v_days_overdue;
   IF v_done THEN
     LEAVE read_loop;
   END IF;
   INSERT INTO tmp_overdue_report
   VALUES (v_line_id, v_agreement_id, v_customer_name,
           v_equipment_id, v_equipment_name, v_due_date, v_days_overdue);
 END LOOP;
 CLOSE cur_overdue;

 SELECT * FROM tmp_overdue_report ORDER BY ExpectedReturnDate;
 DROP TEMPORARY TABLE IF EXISTS tmp_overdue_report;
END$$

CREATE PROCEDURE sp_technician_maintenance_report()
BEGIN
 DECLARE v_done BOOLEAN DEFAULT FALSE;
 DECLARE v_technician_id INT UNSIGNED;
 DECLARE v_technician_name VARCHAR(120);
 DECLARE v_total_cost DECIMAL(14,2);
 DECLARE cur_technician CURSOR FOR
 SELECT t.TechnicianID, t.Name, COALESCE(SUM(m.Cost), 0.00)
 FROM Technician t
 LEFT JOIN MaintenanceRecord m ON m.TechnicianID = t.TechnicianID
 GROUP BY t.TechnicianID, t.Name
 ORDER BY t.TechnicianID;
 DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;
 DECLARE EXIT HANDLER FOR SQLEXCEPTION
 BEGIN
   DROP TEMPORARY TABLE IF EXISTS tmp_technician_cost;
   RESIGNAL;
 END;

 CREATE TEMPORARY TABLE IF NOT EXISTS tmp_technician_cost (
   TechnicianID INT UNSIGNED,
   TechnicianName VARCHAR(120),
   TotalMaintenanceCost DECIMAL(14,2)
 );
 TRUNCATE TABLE tmp_technician_cost;

 OPEN cur_technician;
 read_loop: LOOP
   FETCH cur_technician INTO v_technician_id, v_technician_name, v_total_cost;
   IF v_done THEN
     LEAVE read_loop;
   END IF;
   INSERT INTO tmp_technician_cost
   VALUES (v_technician_id, v_technician_name, v_total_cost);
 END LOOP;
 CLOSE cur_technician;

 SELECT * FROM tmp_technician_cost ORDER BY TechnicianID;
 DROP TEMPORARY TABLE IF EXISTS tmp_technician_cost;
END$$

CREATE PROCEDURE sp_create_rental(
 IN p_customer_id INT UNSIGNED,
 IN p_employee_id INT UNSIGNED,
 IN p_equipment_id INT UNSIGNED,
 IN p_agreed_rate DECIMAL(10,2),
 IN p_issue_date DATE,
 IN p_expected_return_date DATE,
 OUT p_agreement_id INT UNSIGNED,
 OUT p_rental_line_id INT UNSIGNED
)
BEGIN
 DECLARE EXIT HANDLER FOR SQLEXCEPTION
 BEGIN
   ROLLBACK;
   RESIGNAL;
 END;

 IF p_agreed_rate IS NULL OR p_agreed_rate < 0 THEN
   SIGNAL SQLSTATE '45000'
   SET MESSAGE_TEXT = 'Agreed rate must be zero or greater.';
 END IF;
 IF p_issue_date IS NULL OR p_expected_return_date IS NULL
    OR p_expected_return_date < p_issue_date THEN
   SIGNAL SQLSTATE '45000'
   SET MESSAGE_TEXT = 'Expected return date cannot be before issue date.';
 END IF;

 START TRANSACTION;
 INSERT INTO RentalAgreement (CustomerID, EmployeeID, AgreementDate, Status)
 VALUES (p_customer_id, p_employee_id, p_issue_date, 'Active');
 SET p_agreement_id = LAST_INSERT_ID();

 INSERT INTO RentalLine (AgreementID, EquipmentID, AgreedRate, IssueDate,
                         ExpectedReturnDate, LineStatus)
 VALUES (p_agreement_id, p_equipment_id, p_agreed_rate,
         p_issue_date, p_expected_return_date, 'Issued');
 SET p_rental_line_id = LAST_INSERT_ID();
 COMMIT;
END$$

CREATE PROCEDURE sp_return_equipment(
 IN p_rental_line_id INT UNSIGNED,
 IN p_actual_return_date DATE
)
BEGIN
 DECLARE v_rows INT DEFAULT 0;
 DECLARE EXIT HANDLER FOR SQLEXCEPTION
 BEGIN
   ROLLBACK;
   RESIGNAL;
 END;

 IF p_actual_return_date IS NULL THEN
   SIGNAL SQLSTATE '45000'
   SET MESSAGE_TEXT = 'Actual return date is required.';
 END IF;

 START TRANSACTION;
 UPDATE RentalLine
    SET ActualReturnDate = p_actual_return_date,
        LineStatus = 'Returned'
  WHERE RentalLineID = p_rental_line_id
    AND LineStatus IN ('Issued', 'Overdue')
    AND ActualReturnDate IS NULL;
 SET v_rows = ROW_COUNT();

 IF v_rows = 0 THEN
   SIGNAL SQLSTATE '45000'
   SET MESSAGE_TEXT = 'Rental line not found or already returned.';
 END IF;
 COMMIT;
END$$

CREATE FUNCTION fn_rental_charge(p_rental_line_id INT UNSIGNED)
RETURNS DECIMAL(14,2)
READS SQL DATA
BEGIN
 DECLARE v_rate DECIMAL(10,2);
 DECLARE v_issue_date DATE;
 DECLARE v_end_date DATE;
 DECLARE v_days INT;
 DECLARE v_found BOOLEAN DEFAULT TRUE;
 DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_found = FALSE;
 DECLARE EXIT HANDLER FOR SQLEXCEPTION RESIGNAL;

 IF p_rental_line_id IS NULL OR p_rental_line_id = 0 THEN
   SIGNAL SQLSTATE '45000'
   SET MESSAGE_TEXT = 'A valid rental line ID is required.';
 END IF;

 SELECT AgreedRate, IssueDate, COALESCE(ActualReturnDate, CURDATE())
   INTO v_rate, v_issue_date, v_end_date
   FROM RentalLine
  WHERE RentalLineID = p_rental_line_id;

 IF v_found = FALSE THEN
   SIGNAL SQLSTATE '45000'
   SET MESSAGE_TEXT = 'Rental line does not exist.';
 END IF;

 SET v_days = GREATEST(DATEDIFF(v_end_date, v_issue_date), 1);
 RETURN v_rate * v_days;
END$$

CREATE FUNCTION fn_equipment_maintenance_cost(p_equipment_id INT UNSIGNED)
RETURNS DECIMAL(14,2)
READS SQL DATA
BEGIN
 DECLARE v_total DECIMAL(14,2) DEFAULT 0.00;
 DECLARE EXIT HANDLER FOR SQLEXCEPTION RESIGNAL;

 IF p_equipment_id IS NULL OR p_equipment_id = 0 THEN
   SIGNAL SQLSTATE '45000'
   SET MESSAGE_TEXT = 'A valid equipment ID is required.';
 END IF;

 SELECT COALESCE(SUM(Cost), 0.00)
   INTO v_total
   FROM MaintenanceRecord
  WHERE EquipmentID = p_equipment_id;
 RETURN v_total;
END$$

CREATE TRIGGER trg_rentalline_before_insert
BEFORE INSERT ON RentalLine
FOR EACH ROW
BEGIN
 DECLARE v_equipment_status VARCHAR(30);
 DECLARE v_found BOOLEAN DEFAULT TRUE;
 DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_found = FALSE;

 IF NEW.AgreedRate IS NULL OR NEW.AgreedRate < 0 THEN
   SIGNAL SQLSTATE '45000'
   SET MESSAGE_TEXT = 'Agreed rate cannot be negative or NULL.';
 END IF;
 IF NEW.ExpectedReturnDate < NEW.IssueDate THEN
   SIGNAL SQLSTATE '45000'
   SET MESSAGE_TEXT = 'Expected return date cannot be before issue date.';
 END IF;

 SELECT Status INTO v_equipment_status
   FROM Equipment
  WHERE EquipmentID = NEW.EquipmentID
  FOR UPDATE;

 IF v_found = FALSE THEN
   SIGNAL SQLSTATE '45000'
   SET MESSAGE_TEXT = 'Equipment ID does not exist.';
 END IF;
 IF v_equipment_status <> 'Available' THEN
   SIGNAL SQLSTATE '45000'
   SET MESSAGE_TEXT = 'Equipment is not available for rental.';
 END IF;

 UPDATE Equipment SET Status = 'Rented' WHERE EquipmentID = NEW.EquipmentID;
END$$

CREATE TRIGGER trg_rentalline_after_update
AFTER UPDATE ON RentalLine
FOR EACH ROW
BEGIN
 IF OLD.LineStatus <> 'Returned' AND NEW.LineStatus = 'Returned' THEN
   IF NEW.ActualReturnDate IS NULL
      OR NEW.ActualReturnDate < NEW.IssueDate THEN
     SIGNAL SQLSTATE '45000'
     SET MESSAGE_TEXT = 'A valid actual return date is required.';
   END IF;
   UPDATE Equipment SET Status = 'Available' WHERE EquipmentID = NEW.EquipmentID;
 END IF;
END$$

DELIMITER ;
SHOW PROCEDURE STATUS WHERE Db = 'equipment_rental';
SHOW FUNCTION STATUS WHERE Db = 'equipment_rental';
SHOW TRIGGERS;
INSERT INTO Branch (BranchName, City) VALUES ('Ludhiana Main','Ludhiana');
INSERT INTO Supplier (SupplierName) VALUES ('Heavy Machines Pvt Ltd');
INSERT INTO EquipmentCategory (CategoryName, StandardDailyRate) VALUES ('Earth Mover', 5000);
INSERT INTO Equipment (EquipmentName, SerialNumber, PurchaseDate, PurchasePrice, DailyRentalRate, CategoryID, BranchID, SupplierID)
VALUES ('JCB Excavator','SN-1','2021-03-10',2500000,5000,1,1,1),
       ('Mini Loader','SN-2','2022-09-05',900000,3000,1,1,1);
INSERT INTO Customer (Name, IDProofType, IDProofNumber, RegistrationDate)
VALUES ('Rajesh Constructions','GST','GST-1','2024-01-10');
INSERT INTO Employee (Name, Designation, DateOfJoining) VALUES ('Amit Verma','Executive','2022-04-01');
INSERT INTO Technician (Name) VALUES ('Ravi Kumar'),('Manoj Das');
INSERT INTO MaintenanceRecord (EquipmentID, TechnicianID, MaintenanceDate, MaintenanceType, Cost)
VALUES (1,1,'2026-09-10','Preventive',1500),(1,1,'2026-11-05','Repair',3200.50);
INSERT INTO RentalAgreement (CustomerID, EmployeeID, AgreementDate) VALUES (1,1,CURDATE()-INTERVAL 10 DAY);
INSERT INTO RentalLine (AgreementID, EquipmentID, AgreedRate, IssueDate, ExpectedReturnDate)
VALUES (1,2,3000,CURDATE()-INTERVAL 10 DAY,CURDATE()-INTERVAL 5 DAY);
SELECT EquipmentID, EquipmentName, Status FROM Equipment;
SELECT * FROM RentalLine;
CALL sp_overdue_rental_report();
